# frozen_string_literal: true

require "spec_helper"
require "fusuma/plugin/inputs/hidraw/hhkb_usb_parser"
require "fusuma/plugin/inputs/hidraw/hhkb_bluetooth_parser"

module Fusuma
  module Plugin
    module Inputs
      RSpec.shared_examples "HHKB touch start" do |report_prefix|
        let(:device) { double(hidraw_path: File::NULL) }
        let(:parser) { described_class.new(device) }
        let(:zero) { (report_prefix + [0, 0, 0, 0, 0]).pack("C*") }
        let(:movement) { (report_prefix + [0, 0, 255, 0, 0]).pack("C*") }

        def replay(reports)
          now = 0
          allow(Process).to receive(:clock_gettime).and_call_original
          allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC, :millisecond) { now }
          allow(parser).to receive(:read_with_timeout) do
            now, report = reports.shift
            report
          end
          states = []
          parser.parse { |state| states << state }
          states
        end

        it "does not start a touch on isolated zero reports" do
          expect(replay([[0, zero], [101, zero], [202, zero]])).to eq([nil, nil, nil])
        end

        it "starts on the third zero report within the window, including after a timeout" do
          reports = [[0, movement], [30, ""], [40, zero], [90, zero], [140, zero]]
          expect(replay(reports)).to eq([:begin, :end, :end, :end, :begin])
        end

        it "starts immediately on movement and keeps updating on zero reports until timeout" do
          expect(replay([[0, movement], [20, zero], [53, ""]])).to eq([:begin, :update, :end])
        end

        context "with a custom report count and window" do
          let(:parser) { described_class.new(device, touch_start_reports: 2, touch_start_window_ms: 20) }

          it "uses both settings" do
            expect(replay([[0, zero], [21, zero], [41, zero]])).to eq([nil, nil, :begin])
          end
        end
      end

      RSpec.describe Hidraw::HhkbUsbParser do
        include_examples "HHKB touch start", []
      end

      RSpec.describe Hidraw::HhkbBluetoothParser do
        include_examples "HHKB touch start", [1]

        it "does not count a Bluetooth keyboard report toward touch start" do
          keyboard = [127, 0, 0, 0, 0, 0, 0, 0, 0].pack("C*")
          expect(replay([[0, zero], [10, keyboard], [20, zero], [30, zero]])).to eq([nil, nil, nil, :begin])
        end

        it "leaves the three keyboard reports at the reported misfire outside a touch" do
          # Times are milliseconds from 07:47:21 UTC in the real capture.
          pending = File.readlines(File.join(__dir__, "hhkb_bluetooth_resting_reports.txt")).map do |line|
            time, id, x, y = line.split.map(&:to_i)
            report = (id == 1) ? [id, 0, x, y, 0, 0] : [id]
            [time, report.pack("C*")]
          end
          now = 0
          report = nil
          allow(Process).to receive(:clock_gettime).and_call_original
          allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC, :millisecond) { now }
          allow(parser).to receive(:read_with_timeout) do |_, timeout|
            next_time, = pending.first
            if timeout && (next_time.nil? || next_time - now > timeout * 1000)
              now += timeout * 1000
              report = ""
            else
              now, report = pending.shift
              report
            end
          end

          keyboard_states = {}
          parser.parse do |state|
            keyboard_states[now] = state if report.getbyte(0) == 127
          end

          expect(keyboard_states).to include(2736 => nil, 2919 => :end, 3619 => :end)
        end
      end
    end
  end
end
