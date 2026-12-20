# Core shim allowing zinin/sketchup-mcp2 handlers & helpers to run inside
# the unified SU MCP Bridge without pulling in zinin's separate TCP server.
module MCPforSketchUp
  module Core
    class StructuredError < StandardError
      attr_reader :code, :data

      def initialize(code, message, data = nil)
        @code = code
        @data = data || {}
        super(message)
      end
    end

    module Logger
      def self.log(level, msg)
        KhuongDoan::SuMcp.log("[#{level}] #{msg}")
      rescue StandardError
        nil
      end

      def self.log_error(tool, err)
        KhuongDoan::SuMcp.log("[ERROR] #{tool}: #{err.class}: #{err.message}")
      rescue StandardError
        nil
      end
    end
  end
end
