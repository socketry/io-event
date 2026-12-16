# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "io/event"
require "io/event/selector"

HangupWait = Sus::Shared("hangup wait") do
	it "wakes a write waiter with IO::WRITABLE when the read end closes" do
		input, output = IO.pipe
		
		begin
			chunk = "x" * 4096
			256.times{output.write_nonblock(chunk)}
		rescue IO::WaitWritable
			# Pipe buffer is now full.
		end
		
		result = :unset
		writer = Fiber.new do
			result = selector.io_wait(Fiber.current, output, IO::WRITABLE)
		end
		
		writer.transfer
		expect(writer).to be(:alive?)
		
		input.close
		
		selector.select(0.5)
		
		expect(writer).not.to be(:alive?)
		expect(result).to be == IO::WRITABLE
		expect(selector.select(0)).to be == 0
	ensure
		input.close unless input.closed?
		output.close unless output.closed?
	end
	
	it "wakes a read waiter with IO::READABLE only when the write end closes" do
		input, output = IO.pipe
		result = :unset
		
		reader = Fiber.new do
			result = selector.io_wait(Fiber.current, input, IO::READABLE)
		end
		
		reader.transfer
		output.close
		
		selector.select(0.5)
		
		expect(reader).not.to be(:alive?)
		expect(result).to be == IO::READABLE
	ensure
		input.close unless input.closed?
		output.close unless output.closed?
	end
end

[:EPoll, :URing].each do |name|
	next unless IO::Event::Selector.const_defined?(name, false)
	klass = IO::Event::Selector.const_get(name, false)
	
	describe(klass, unique: name) do
		before do
			@loop = Fiber.current
			@selector = subject.new(@loop)
		end
		
		after do
			@selector&.close
		end
		
		attr :loop
		attr :selector
		
		it_behaves_like HangupWait
	end
end
