# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "io/event/selector"
require "objspace"

return unless defined?(IO::Event::Selector::KQueue)

describe IO::Event::Selector::KQueue do
	before do
		@selector = subject.new(Fiber.current)
	end
	
	after do
		@selector&.close
	end
	
	attr :selector
	
	it "can be allocated safely under GC.stress" do
		GC.stress = true
		allocated = subject.allocate
		GC.stress = false
		
		expect(allocated).to be_a(subject)
	ensure
		GC.stress = false
	end
	
	with "#process_wait" do
		it "does not expand descriptor storage when waiting on a process" do
			before = ObjectSpace.memsize_of(selector)
			result = nil
			
			fiber = Fiber.new do
				pid = Process.spawn("true")
				result = selector.process_wait(Fiber.current, pid, 0)
			end
			
			fiber.transfer
			selector.select(1) while fiber.alive?
			
			expect(result).to be(:success?)
			expect(ObjectSpace.memsize_of(selector)).to be == before
		end
		
		it "can wait on multiple child processes concurrently" do
			input1, output1 = IO.pipe
			input2, output2 = IO.pipe
			pid1 = Process.spawn("cat", in: input1, out: File::NULL)
			pid2 = Process.spawn("cat", in: input2, out: File::NULL)
			input1.close
			input2.close
			input1 = input2 = nil
			
			order = []
			results = {}
			
			fiber1 = Fiber.new do
				results[pid1] = selector.process_wait(Fiber.current, pid1, 0)
				order << pid1
			end
			
			fiber2 = Fiber.new do
				results[pid2] = selector.process_wait(Fiber.current, pid2, 0)
				order << pid2
			end
			
			fiber1.transfer
			fiber2.transfer
			
			output2.close
			output2 = nil
			selector.select(1) while fiber2.alive?
			
			expect(order).to be == [pid2]
			expect(fiber1).to be(:alive?)
			
			output1.close
			output1 = nil
			selector.select(1) while fiber1.alive?
			
			expect(order).to be == [pid2, pid1]
			expect(results[pid1]).to be(:success?)
			expect(results[pid2]).to be(:success?)
		ensure
			input1&.close
			output1&.close
			input2&.close
			output2&.close
			
			[pid1, pid2].compact.each do |pid|
				Process.kill(:KILL, pid) rescue nil
				Process.wait(pid) rescue nil
			end
		end
		
		it "keeps waiting when another fiber waiting on the same process is cancelled" do
			input, output = IO.pipe
			pid = Process.spawn("cat", in: input, out: File::NULL)
			input.close
			input = nil
			
			cancelled = false
			result = nil
			
			fiber1 = Fiber.new do
				selector.process_wait(Fiber.current, pid, 0)
			rescue RuntimeError
				cancelled = true
			end
			
			fiber2 = Fiber.new do
				result = selector.process_wait(Fiber.current, pid, 0)
			end
			
			fiber1.transfer
			fiber2.transfer
			
			fiber1.raise(RuntimeError.new("cancelled"))
			expect(cancelled).to be == true
			
			output.close
			output = nil
			selector.select(1) while fiber2.alive?
			
			expect(result).to be(:success?)
			expect(result.pid).to be == pid
		ensure
			input&.close
			output&.close
			
			if pid
				Process.kill(:KILL, pid) rescue nil
				Process.wait(pid) rescue nil
			end
		end
		
		it "handles cancellation cleanly when no other waiter remains" do
			input, output = IO.pipe
			pid = Process.spawn("cat", in: input, out: File::NULL)
			input.close
			input = nil
			
			cancelled = false
			
			fiber = Fiber.new do
				selector.process_wait(Fiber.current, pid, 0)
			rescue RuntimeError
				cancelled = true
			end
			
			fiber.transfer
			fiber.raise(RuntimeError.new("cancelled"))
			expect(cancelled).to be == true
			
			output.close
			output = nil
			
			_, status = Process.wait2(pid)
			pid = nil
			expect(status).to be(:success?)
			expect(selector.select(0)).to be == 0
		ensure
			input&.close
			output&.close
			
			if pid
				Process.kill(:KILL, pid) rescue nil
				Process.wait(pid) rescue nil
			end
		end
		
		it "marks waiting process fibers across garbage collection and compaction" do
			input, output = IO.pipe
			io_input, io_output = IO.pipe
			pid = Process.spawn("cat", in: input, out: File::NULL)
			input.close
			input = nil
			
			process_result = nil
			io_result = nil
			
			process_fiber = Fiber.new do
				process_result = selector.process_wait(Fiber.current, pid, 0)
			end
			
			io_fiber = Fiber.new do
				io_result = selector.io_wait(Fiber.current, io_input, IO::READABLE)
			end
			
			process_fiber.transfer
			io_fiber.transfer
			
			GC.start(full_mark: true, immediate_sweep: true)
			GC.compact if GC.respond_to?(:compact)
			
			io_output.write(".")
			output.close
			output = nil
			
			selector.select(1) while process_fiber.alive? || io_fiber.alive?
			
			expect(process_result).to be(:success?)
			expect(process_result.pid).to be == pid
			expect(io_result).to be == IO::READABLE
		ensure
			input&.close
			output&.close
			io_input&.close
			io_output&.close
			
			if pid
				Process.kill(:KILL, pid) rescue nil
				Process.wait(pid) rescue nil
			end
		end
	end
end
