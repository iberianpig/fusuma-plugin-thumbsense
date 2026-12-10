# frozen_string_literal: true

module Fusuma
  module Plugin
    module Inputs
      class Hidraw
        class HhkbTouchStart
          DEFAULT_REPORTS = 3
          DEFAULT_WINDOW_MS = 100

          def initialize(reports:, window_ms:)
            raise ArgumentError, "touch_start_reports must be positive" unless reports.positive?
            raise ArgumentError, "touch_start_window_ms must be positive" unless window_ms.positive?

            @reports = reports
            @window_ms = window_ms
            @report_times = []
          end

          def ready?(report, movement_offset)
            # x and y are signed bytes, but their sign does not affect this test.
            return false if report.bytesize < movement_offset + 4
            return true unless report.getbyte(movement_offset).zero? && report.getbyte(movement_offset + 1).zero?

            now = monotonic_ms
            @report_times.shift while @report_times.first && now - @report_times.first > @window_ms
            @report_times << now
            @report_times.size >= @reports
          end

          def reset
            @report_times.clear
          end

          private

          def monotonic_ms
            Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
          end
        end
      end
    end
  end
end
