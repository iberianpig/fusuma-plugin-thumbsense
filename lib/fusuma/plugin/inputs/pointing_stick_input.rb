# frozen_string_literal: true

require "fusuma/device"

require_relative "hidraw/device"
require_relative "hidraw/hhkb_bluetooth_parser"
require_relative "hidraw/hhkb_usb_parser"

module Fusuma
  module Plugin
    module Inputs
      # Read pointing stick events
      class PointingStickInput < Input
        def config_param_types
          {
            device_name_pattern: String,
            touch_start_reports: Integer,
            touch_start_window_ms: Integer
          }
        end

        def initialize
          super
          @device_name_pattern = config_params(:device_name_pattern)
          @touch_start_reports = positive_config_param(:touch_start_reports, Hidraw::HhkbTouchStart::DEFAULT_REPORTS)
          @touch_start_window_ms = positive_config_param(:touch_start_window_ms, Hidraw::HhkbTouchStart::DEFAULT_WINDOW_MS)
        end

        def io
          @io ||= begin
            reader, writer = IO.pipe
            Thread.new do
              process_device_events(writer)
              writer.close
            end

            reader
          end
        end

        def process_device_events(writer)
          # If device_name_pattern is not set, this plugin is not used, so block the thread.
          sleep if @device_name_pattern.nil?

          hidraw_device = find_hidraw_device(@device_name_pattern, wait: 3)
          hidraw_parser = select_hidraw_parser(hidraw_device.bustype)

          mouse_state = nil

          hidraw_parser.new(
            hidraw_device,
            touch_start_reports: @touch_start_reports,
            touch_start_window_ms: @touch_start_window_ms
          ).parse do |new_state|
            # Write state to pipe only when it changes
            next if mouse_state == new_state

            mouse_state = new_state
            writer.puts(mouse_state)
          end
        rescue Errno::EIO, Errno::ENOENT => e
          MultiLogger.error "#{self.class.name}: #{e.message}"
          MultiLogger.info "Reconnecting pointing stick device..."
          retry
        end

        # Override Input#read_from_io
        def read_from_io
          status = io.readline(chomp: true)
          Events::Records::GestureRecord.new(gesture: "touch", status: status, finger: 1, delta: nil)
        rescue EOFError => e
          MultiLogger.error "#{self.class.name}: #{e}"
          MultiLogger.error "Shutdown fusuma process..."
          Process.kill("TERM", Process.pid)
        end

        private

        def positive_config_param(key, default)
          value = config_params(key) || default
          return value if value.positive?

          MultiLogger.error "`#{config_index.keys.join(".")}.#{key}` must be positive."
          exit 1
        end

        # Retry and wait until hidraw is found
        def find_hidraw_device(device_name_pattern, wait:)
          device_finder = Hidraw::DeviceFinder.new
          logged = false
          loop do
            device = device_finder.find(device_name_pattern)
            if device
              MultiLogger.info "Found pointing stick device: #{device_name_pattern}"

              return device
            end

            MultiLogger.warn "No pointing stick device found: #{device_name_pattern}" unless logged
            logged = true

            sleep wait
          end
        end

        # Select parser based on the bus type
        # @param bustype [Integer]
        def select_hidraw_parser(bustype)
          case bustype
          when Hidraw::Device::BUS_BLUETOOTH
            Hidraw::HhkbBluetoothParser
          when Hidraw::Device::BUS_USB
            Hidraw::HhkbUsbParser
          else
            MultiLogger.error "Unsupported bus type: #{bustype}"
            exit 1
          end
        end
      end
    end
  end
end
