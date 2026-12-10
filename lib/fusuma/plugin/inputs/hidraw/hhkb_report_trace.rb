# frozen_string_literal: true

require "time"

module Fusuma
  module Plugin
    module Inputs
      class Hidraw
        class HhkbReportTrace
          def initialize(path, bluetooth:)
            @path = path
            @bluetooth = bluetooth
          end

          def describe(report)
            now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            interval_ms = @last_report_at ? format("%.3f", (now - @last_report_at) * 1000) : "-"
            @last_report_at = now
            id = report.getbyte(0) if @bluetooth
            line = "hhkb-report timestamp=#{Time.now.utc.iso8601(6)} device=#{@path} interval_ms=#{interval_ms} report_id=#{id || "-"} length=#{report.bytesize}"
            offset = @bluetooth ? 1 : 0
            mouse = @bluetooth ? id == 1 && report.bytesize >= 6 : report.bytesize == 5
            return line unless mouse

            buttons, x, y, wheel, pan = report.byteslice(offset, 5).unpack("Ccccc")
            "#{line} buttons=#{buttons} x=#{x} y=#{y} wheel=#{wheel} pan=#{pan} raw=#{report.unpack1("H*")}"
          end
        end
      end
    end
  end
end
