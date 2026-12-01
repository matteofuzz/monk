require_relative "test_helper"
require_relative "live_browser_helpers"
require "uri"

# `monk-live:refetch`: the app changed the URL (a search as you type) and
# asks Live for the page it now names.
class LiveClientRefetchBrowserTest < Minitest::Test
  ALLOW = proc { |_subject, _topic| true }

  include LiveBrowserHelpers

  def test_the_event_refetches_the_url_and_morphs_the_page
    serve_search
    open_search

    refetch("?q=ma")

    wait_for("refetch") { app_resyncs.size == 1 }
    assert_equal %w[mario marta], results
    assert_equal "/page?q=ma", @pages.page_paths.last
    assert_equal [{ "reason" => "app" }], app_resyncs
  end

  # Typing "m", "ma", "mari" while the first answer is still on its way:
  # one more fetch, of the URL as it is then, never an older page last.
  def test_refetches_during_a_fetch_end_in_one_more_of_the_latest_url
    serve_search(delay: 0.8)
    open_search

    hits = @pages.page_hits
    refetch("?q=m")
    wait_for("first fetch in flight") { @pages.page_hits == hits + 1 }
    refetch("?q=ma")
    refetch("?q=mari")

    wait_for("both answers", timeout: 6) { app_resyncs.size == 2 }
    sleep 1.0
    assert_equal ["/page?q=m", "/page?q=mari"], @pages.page_paths.last(2)
    assert_equal hits + 2, @pages.page_hits
    assert_equal %w[mario], results
  end

  # Letters typed after a query was sent survive its (older) answer.
  def test_the_field_being_typed_in_keeps_its_value_and_focus
    serve_search(delay: 0.5)
    open_search
    run_js("const q = document.querySelector('#q'); q.focus(); q.value = 'm'; window.__q = q;")

    refetch("?q=m")
    run_js("const q = document.querySelector('#q'); q.value = 'mar'; q.setSelectionRange(3, 3);")

    wait_for("refetch") { app_resyncs.size == 1 }
    assert_equal %w[mario marta], results
    assert_equal [true, "mar", 3],
      run_js("const q = document.activeElement; return [q === window.__q, q.value, q.selectionStart];")
  end

  def test_a_page_without_topics_refetches_without_a_socket
    serve_search(topic: false)
    @page.go_to("http://127.0.0.1:#{@pages.port}/page")
    wait_for("page") { evaluate("document.querySelector('#results') !== null") }

    refetch("?q=marta")

    wait_for("refetch") { app_resyncs.size == 1 }
    assert_equal %w[marta], results
    assert_equal 0, evaluate("window.__sockets")
  end

  def test_a_refetch_answered_with_a_redirect_stops_and_leaves_the_page_alone
    fast_backoff!
    serve_search
    open_search
    @pages.serve_page("", status: 302, headers: { "location" => "/login" })

    refetch("?q=ma")

    wait_for("stop") { events("stopped").size == 1 }
    assert_equal [{ "reason" => "redirected" }], events("stopped")
    assert_equal %w[mario marta luigi], results
  end

  private

  NAMES = %w[mario marta luigi].freeze

  def serve_search(delay: 0, topic: true)
    @pages.serve_by_path do |path|
      query = URI.decode_www_form(path.split("?", 2)[1].to_s).to_h.fetch("q", "")
      items = NAMES.select { |name| name.start_with?(query) }.map { |name| %(<li id="r-#{name}">#{name}</li>) }
      body = <<~HTML
        <form method="get" action="/page"><input type="search" id="q" name="q" value="#{query}"></form>
        <ul id="results"#{' data-live-topic="t:1"' if topic}>#{items.join}</ul>
      HTML
      [page_html(body), delay]
    end
  end

  def open_search
    @page.go_to("http://127.0.0.1:#{@pages.port}/page")
    wait_for_first_resync
  end

  def refetch(search)
    run_js(<<~JS)
      history.replaceState(null, "", "/page#{search}");
      document.dispatchEvent(new CustomEvent("monk-live:refetch"));
    JS
  end

  def app_resyncs
    events("resynced").select { |detail| detail["reason"] == "app" }
  end

  def results
    evaluate("[...document.querySelectorAll('#results li')].map(li => li.textContent)")
  end
end

# A subscribe acknowledged slowly (its rule takes a while) leaves a window
# where the page's topic isn't registered yet: whatever a refetch in that
# window shows, a change after it reaches the page only through the resync
# that follows the ack (ADR 0021).
class LiveClientRefetchAckBrowserTest < Minitest::Test
  ALLOW = proc do |_subject, topic|
    sleep 1.5 if topic.start_with?("t:slow")
    true
  end

  include LiveBrowserHelpers

  def test_a_refetch_before_the_first_ack_still_resyncs_after_it
    state = "v1"
    # The app refetches as soon as its page loads, long before the ack.
    on_load = %(<script>document.addEventListener("DOMContentLoaded",
      () => document.dispatchEvent(new CustomEvent("monk-live:refetch")));</script>)
    @pages.serve_by_path do
      html = page_html(%(<p id="s" data-live-topic="t:slow">#{state}</p>))
      @pages.page_hits == 1 ? html.sub("<body>", "<body>#{on_load}") : html
    end
    @page.go_to("http://127.0.0.1:#{@pages.port}/page")

    wait_for("refetch before the ack") { events("resynced").any? { |d| d["reason"] == "app" } }
    assert_empty events("subscribed"), "the ack came before the refetch: no window tested"
    state = "v2" # published now, before the subscribe: no patch reaches the page

    wait_for("resync after the ack", timeout: 6) { events("resynced").any? { |d| d["reason"] == "first" } }
    assert_equal "v2", evaluate("document.querySelector('#s').textContent")
  end

  def test_a_refetch_that_brings_a_new_topic_resyncs_once_it_is_subscribed
    state = "v1"
    @pages.serve_by_path do |path|
      slow = path.include?("show=1") ? %(<p id="s" data-live-topic="t:slow">#{state}</p>) : ""
      page_html(%(<p data-live-topic="t:1">list</p>#{slow}))
    end
    @page.go_to("http://127.0.0.1:#{@pages.port}/page")
    wait_for_first_resync

    run_js(<<~JS)
      history.replaceState(null, "", "/page?show=1");
      document.dispatchEvent(new CustomEvent("monk-live:refetch"));
    JS
    wait_for("refetch") { events("resynced").count { |d| d["reason"] == "app" } == 1 }
    state = "v2" # published before t:slow is registered: no patch reaches the page

    wait_for("resync after the new topic's ack", timeout: 6) do
      events("resynced").count { |d| d["reason"] == "app" } == 2
    end
    assert_equal "v2", evaluate("document.querySelector('#s').textContent")
    assert_equal [%w[t:1], %w[t:slow]], events("subscribed").map { |d| d["topics"] }
  end
end
