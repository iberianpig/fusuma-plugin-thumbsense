# frozen_string_literal: true

require "fusuma/multi_logger"
require_relative "hhkb_report_trace"
require_relative "hhkb_touch_start"

module Fusuma
  module Plugin
    module Inputs
      class Hidraw
        class HhkbUsbParser
          BASE_TIMEOUT = 0.03  # Base timeout value for reading reports
          MAX_TIMEOUT = 0.2    # Maximum timeout value before failure
          MULTIPLIER = 1.1     # Multiplier to exponentially increase timeout

          MAX_REPORT_SIZE = 5  # Maximum report size in bytes

          # @param hidraw_device [Hidraw::Device] the HID raw device
          def initialize(hidraw_device, touch_start_reports: HhkbTouchStart::DEFAULT_REPORTS,
            touch_start_window_ms: HhkbTouchStart::DEFAULT_WINDOW_MS)
            @hidraw_device = hidraw_device
            @touch_start = HhkbTouchStart.new(reports: touch_start_reports, window_ms: touch_start_window_ms)
          end

          # Parse HID raw device events.
          def parse
            File.open(@hidraw_device.hidraw_path, "rb") do |device|
              timeout = nil
              @touch_start.reset
              trace = HhkbReportTrace.new(@hidraw_device.hidraw_path, bluetooth: false)

              # Continuously read reports from the device.
              while (report = read_with_timeout(device, timeout))
                mouse_state = if report.empty?
                  # Handle timeout case
                  :end
                else
                  case mouse_state
                  when :begin, :update
                    :update
                  else
                    if @touch_start.ready?(report, 1)
                      @touch_start.reset
                      :begin
                    else
                      mouse_state
                    end
                  end
                end

                case mouse_state
                when :begin, :update
                  timeout = update_timeout(timeout)
                when :end
                  timeout = nil
                end

                if !report.empty? && MultiLogger.instance.debug_mode?
                  MultiLogger.debug("#{trace.describe(report)} state=#{mouse_state || "-"}")
                end

                yield mouse_state
              end
            end
          end

          # Reads the HID report from the device with a timeout.
          # @param device [File] the opened device file
          # @param timeout [Float] the timeout duration
          # @return [String] the HID report as bytes or an empty string on timeout
          def read_with_timeout(device, timeout)
            # puts "Timeout: #{timeout}"  # Log timeout for debugging
            Timeout.timeout(timeout) { device.read(MAX_REPORT_SIZE) }
          rescue Timeout::Error
            ""
          end

          # Update the timeout based on previous value.
          # @param timeout [Float, nil] previously set timeout
          # @return [Float] the updated timeout value
          def update_timeout(timeout)
            return BASE_TIMEOUT if timeout.nil?

            [timeout * MULTIPLIER, MAX_TIMEOUT].min
          end
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  require "timeout"

  require_relative "device"
  require "fusuma/plugin/inputs/libinput_command_input"

  device = Fusuma::Plugin::Inputs::Hidraw::DeviceFinder.new.find("HHKB-Studio")
  return if device.nil?

  puts "Device: #{device.name} (#{device.vendor_id}:#{device.product_id})"
  if device.bustype == Fusuma::Plugin::Inputs::Hidraw::Device::BUS_USB
    Fusuma::Plugin::Inputs::Hidraw::HhkbUsbParser.new(device).parse do |state|
      puts "Touch state: #{state}"
    end
  else
    puts "Bustype is not USB"
  end
end
