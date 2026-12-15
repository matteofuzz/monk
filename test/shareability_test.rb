require_relative "test_helper"

# Each Ractor error an app's code runs into says what to write instead:
# the causes Ruby reports at boot, and a constant that isn't shareable,
# which fails only in the worker that reads it.
class ShareabilityTest < Minitest::Test
  NOT_SHAREABLE = [] # rubocop:disable Style/MutableConstant -- the point of the test

  def test_a_block_whose_self_isnt_shareable_says_to_define_it_in_a_class_body
    block = proc { 1 } # self is this test, an object worker Ractors can't share

    error = assert_raises(Monk::UnshareableBlockError) { Monk::Shareability.shareable!(block, "a block") }

    assert_match(/\Aa block is not Ractor-shareable: Proc's self is not shareable/, error.message)
    assert_match(/\nFix: define the block in a class or module body/, error.message)
  end

  def test_a_route_capturing_a_mutable_local_names_it
    hits = []
    app = Class.new(Monk::Base) { get("/hits") { hits.size } }

    error = assert_raises(Monk::UnshareableRouteError) { app.freeze! }

    assert_match(%r{\AGET /hits is not Ractor-shareable: }, error.message)
    assert_match(/\nFix: `hits` holds a mutable value\. Make it a constant built with Ractor\.make_shareable/,
      error.message,)
  end

  def test_a_route_changing_an_outer_local_says_where_state_goes
    count = 0
    app = Class.new(Monk::Base) { get("/hits") { count += 1 } }

    error = assert_raises(Monk::UnshareableRouteError) { app.freeze! }

    assert_match(/\nFix: the block changes `count`, a local variable outside it.* Monk::StateRactor/, error.message)
  end

  def test_a_route_capturing_a_local_reassigned_later_names_it
    name = "a"
    app = Class.new(Monk::Base) { get("/name") { name } }
    name = "b" # reassigned after the block: the point of the test

    error = assert_raises(Monk::UnshareableRouteError) { app.freeze! }

    assert_match(/\nFix: `name` is assigned again after the block/, error.message)
  end

  def test_a_state_ractor_update_written_in_a_route_says_to_define_it_in_a_class_body
    counter = Monk::StateRactor.new(0)

    error = assert_raises(Monk::UnshareableBlockError) { counter.update { |v| v + 1 } }

    assert_match(/\AStateRactor#update block is not Ractor-shareable: .*\nFix: define the block/m, error.message)
  end

  def test_an_unrecognized_message_is_left_as_it_is
    assert_nil Monk::Shareability.fix("something else")
    assert_equal "something else", Monk::Shareability.explain("something else")
  end

  def test_an_unshareable_constant_read_by_a_route_logs_its_fix_with_the_500
    app = Class.new(Monk::Base) { get("/list") { NOT_SHAREABLE.size.to_s } }

    status, log = with_log do |dir|
      app.freeze!
      status, = Ractor.new(app) { |a| a.call("REQUEST_METHOD" => "GET", "PATH_INFO" => "/list") }.value
      [status, File.read(File.join(dir, "test.log"))]
    end

    assert_equal 500, status
    assert_match(%r{GET /list raised Ractor::IsolationError: .*ShareabilityTest::NOT_SHAREABLE}, log)
    assert_match(/\nFix: `ShareabilityTest::NOT_SHAREABLE` isn't shareable\. Define it with Ractor\.make_shareable/,
      log,)
  end
end
