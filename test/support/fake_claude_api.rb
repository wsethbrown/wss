require "socket"
require "json"

# A stand-in for the Claude API on localhost, so tests of
# Bottles::SameBottleJudge exercise the real SDK (request shape, parsing,
# timeouts, error classes) without touching the network.
#
#   FakeClaudeApi.run(answer: { candidates: [...] }) do |api|
#     ...code that calls the judge...
#     api.requests  # => parsed JSON bodies the SDK sent
#     api.headers   # => raw request heads
#   end
#
# Options: answer (Hash, sent as the text block's JSON), text (String, sent as
# the text block verbatim), status (HTTP status), delay (seconds before
# answering), stop_reason.
class FakeClaudeApi
  attr_reader :requests, :headers

  def self.run(**options)
    api = new(**options)
    previous = ENV.to_h.slice("ANTHROPIC_API_KEY", "ANTHROPIC_BASE_URL")
    ENV["ANTHROPIC_API_KEY"] = "test-key-not-real"
    ENV["ANTHROPIC_BASE_URL"] = api.url
    yield api
  ensure
    %w[ANTHROPIC_API_KEY ANTHROPIC_BASE_URL].each { |name| previous&.key?(name) ? ENV[name] = previous[name] : ENV.delete(name) }
    api&.stop
  end

  def initialize(answer: nil, text: nil, status: 200, delay: 0, stop_reason: "end_turn")
    @text = text || answer.to_json
    @status = status
    @delay = delay
    @stop_reason = stop_reason
    @requests = []
    @headers = []
    @server = TCPServer.new("127.0.0.1", 0)
    @thread = Thread.new { serve }
  end

  def url = "http://127.0.0.1:#{@server.addr[1]}"

  def stop
    @thread.kill
    @server.close
  rescue IOError
    nil
  end

  private

  def serve
    loop do
      client = @server.accept
      head = +""
      head << client.readpartial(1) until head.end_with?("\r\n\r\n")
      body = client.read(head[/content-length: (\d+)/i, 1].to_i)
      @headers << head
      @requests << JSON.parse(body)
      sleep @delay if @delay.positive?
      payload = @status == 200 ? message : { type: "error", error: { type: "api_error", message: "boom" } }
      json = payload.to_json
      client.write "HTTP/1.1 #{@status} X\r\nContent-Type: application/json\r\nContent-Length: #{json.bytesize}\r\nConnection: close\r\n\r\n#{json}"
      client.close
    rescue IOError, SystemCallError
      next
    end
  end

  def message
    { id: "msg_test", type: "message", role: "assistant", model: "claude-haiku-5-5",
      stop_reason: @stop_reason, stop_sequence: nil,
      content: [ { type: "thinking", thinking: "", signature: "sig" }, { type: "text", text: @text } ],
      usage: { input_tokens: 10, output_tokens: 10 } }
  end
end
