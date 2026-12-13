require "test_helper"
require_relative "../../support/fake_claude_api"

class Bottles::SameBottleJudgeTest < ActiveSupport::TestCase
  setup do
    @long = Bottle.create!(name: "Bardstown Bourbon Company Collaborative Series Silver Oak", style: "Bourbon", abv: 54.0)
    @other = Bottle.create!(name: "Bardstown Origin Series Bourbon", distillery: "Bardstown Bourbon Company")
    BottleAlias.create!(bottle: @long, name: "BBC Silver Oak", source: "member")
    @typed = { name: "bardstown silver oak", distillery: nil, style: "Bourbon", abv: nil }
    @cache = ActiveSupport::Cache::MemoryStore.new
    Rails.stubs(:cache).returns(@cache)
  end

  def judge = Bottles::SameBottleJudge.call(typed: @typed, candidates: [ @long, @other ])

  def answer(first, second = "different")
    { candidates: [ { candidate: 1, verdict: first, reason: "Same label, shorter name." },
                    { candidate: 2, verdict: second, reason: "A different release." } ] }
  end

  test "off without a key: no request, no verdicts" do
    assert_nil ENV["ANTHROPIC_API_KEY"], "tests must run without a real key"
    Anthropic::Client.expects(:new).never
    assert_equal({}, judge)
  end

  test "same, different and unsure come back per candidate" do
    FakeClaudeApi.run(answer: answer("same", "different")) do
      verdicts = judge
      assert_equal "same", verdicts[@long.id].verdict
      assert_equal "Same label, shorter name.", verdicts[@long.id].reason
      assert_equal "different", verdicts[@other.id].verdict
    end
    @cache.clear
    FakeClaudeApi.run(answer: answer("unsure", "unsure")) do
      assert_equal %w[unsure unsure], judge.values.map(&:verdict)
    end
  end

  test "the request carries bottle facts only, a small model, a schema and no retries" do
    FakeClaudeApi.run(answer: answer("same")) do |api|
      judge
      assert_equal 1, api.requests.size
      request = api.requests.first
      assert_equal "claude-haiku-5-5", request["model"]
      assert_equal "json_schema", request.dig("output_config", "format", "type")
      assert_equal %w[same different unsure],
                   request.dig("output_config", "format", "schema", "properties", "candidates", "items", "properties", "verdict", "enum")
      assert_nil request["temperature"]
      assert_match(/ages?/i, request["system"])
      assert_match(/single-barrel|store pick/i, request["system"])

      facts = JSON.parse(request["messages"].sole["content"])
      assert_equal({ "name" => "bardstown silver oak", "style" => "Bourbon" }, facts["typed"])
      assert_equal [ 1, 2 ], facts["candidates"].map { |c| c["candidate"] }
      assert_equal [ "BBC Silver Oak" ], facts["candidates"].first["aliases"]
      assert_equal %w[abv aliases candidate distillery name style], facts["candidates"].flat_map(&:keys).uniq.sort

      sent = request["messages"].to_json
      [ users(:jane).email, "user_id", "society", "review" ].each { |private_thing| assert_not_includes sent, private_thing }
      assert_match(/x-stainless-retry-count: 0/i, api.headers.sole)
    end
  end

  test "a judgment is cached for the same typed name and candidates" do
    FakeClaudeApi.run(answer: answer("same")) do |api|
      first = judge
      second = judge
      assert_equal 1, api.requests.size
      assert_equal first[@long.id].verdict, second[@long.id].verdict

      @typed[:name] = "Bardstown   Silver Oak!" # same key, same candidates
      judge
      assert_equal 1, api.requests.size

      Bottles::SameBottleJudge.call(typed: @typed, candidates: [ @long ])
      assert_equal 2, api.requests.size
    end
  end

  test "a timeout falls back to no verdicts, once, and is not cached" do
    Bottles::SameBottleJudge.stubs(:timeout).returns(0.3)
    FakeClaudeApi.run(answer: answer("same"), delay: 1.5) do |api|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      assert_equal({}, judge)
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1.2
      assert_equal 1, api.requests.size, "no retry in the request path"
    end
    FakeClaudeApi.run(answer: answer("same")) do |api|
      assert_equal "same", judge[@long.id].verdict
      assert_equal 1, api.requests.size, "the failed attempt was not cached"
    end
  end

  test "an API error falls back to no verdicts" do
    FakeClaudeApi.run(status: 500) do |api|
      assert_equal({}, judge)
      assert_equal 1, api.requests.size
    end
    FakeClaudeApi.run(status: 401) { assert_equal({}, judge) }
  end

  test "a malformed answer falls back to no verdicts" do
    [
      { text: "I think they are the same." },
      { text: '{"candidates": "yes"}' },
      { answer: { candidates: [ { candidate: 1, verdict: "identical", reason: "x" } ] } },
      { answer: { candidates: [ { candidate: 9, verdict: "same", reason: "x" } ] } },
      { answer: answer("same"), stop_reason: "max_tokens" },
      { answer: answer("same"), stop_reason: "refusal" }
    ].each do |options|
      FakeClaudeApi.run(**options) { assert_equal({}, judge, options.inspect) }
    end
  end

  test "nothing about the key or the reply is raised or logged as an error class leak" do
    log = StringIO.new
    Rails.stubs(:logger).returns(ActiveSupport::Logger.new(log))
    FakeClaudeApi.run(status: 401) { judge }
    assert_match(/Same-bottle judge/, log.string)
    assert_no_match(/test-key-not-real/, log.string)
  end

  test "no candidates, no request" do
    FakeClaudeApi.run(answer: answer("same")) do |api|
      assert_equal({}, Bottles::SameBottleJudge.call(typed: @typed, candidates: []))
      assert_empty api.requests
    end
  end
end
