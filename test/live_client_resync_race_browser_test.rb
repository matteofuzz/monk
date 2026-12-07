require_relative "test_helper"
require_relative "live_browser_helpers"

# A patch that overtakes a resync's response: the server renders the page
# (state v0), a change is committed and published (v1), and its patch, a
# small frame on an open socket, reaches the page before the response does.
# Morphing that response in would put v0 back, and nothing would resync
# again: no seq gap, and the resync succeeded. Since ADR 0021 every page
# load resyncs once, so this happens whenever someone acts on a page just
# opened.
#
# The page must end on v1 and never show v0 once it has shown v1: an app
# that diffs a region on patched/resynced (a "someone joined" sound) would
# see the revert and its undoing as two more changes.
class LiveClientResyncRaceBrowserTest < Minitest::Test
  ALLOW = proc { |_subject, _topic| true }

  include LiveBrowserHelpers

  STATUS = %(<p id="status"><%= locals[:value] %></p>).freeze
  ITEM = %(<li id="item-<%= locals[:name] %>"><%= locals[:name] %></li>).freeze

  # The first resync's fetch (the page's second hit) is held back this long,
  # its markup rendered before the hold, as a server's would be.
  IN_FLIGHT = 1.0

  def test_a_replace_that_overtakes_the_first_resync_is_not_undone_by_it
    with_frozen_views({ "status.erb" => STATUS }) do
      value = "v0"
      serve_with_slow_first_resync { %(<div data-live-topic="t:1"><p id="status">#{value}</p></div>) }
      open_racing_page(record: "document.querySelector('#status')?.textContent")

      value = "v1" # committed after the resync's render, then published
      @publisher.patch("t:1", to: "#status", partial: "status", mode: :replace, value: "v1")
      wait_for("patch") { events("patched").size == 1 }

      settle
      assert_equal "v1", evaluate("document.querySelector('#status').textContent")
      assert_equal ["v1"], seen_states.drop_while { |state| state == "v0" }.uniq,
        "the page went back to the state rendered before the patch"
    end
  end

  # An appended item is in no later patch: once a stale morph drops it, it
  # is gone until a reload.
  def test_an_append_that_overtakes_the_first_resync_is_not_lost
    with_frozen_views({ "item.erb" => ITEM }) do
      names = %w[ada]
      serve_with_slow_first_resync do
        %(<ul id="list" data-live-topic="t:1">#{items(names)}</ul>)
      end
      open_racing_page(record: "[...document.querySelectorAll('#list li')].map(li => li.textContent).join(',')")

      names += %w[bob]
      @publisher.append("t:1", to: "#list", partial: "item", name: "bob")
      names += %w[carol]
      @publisher.append("t:1", to: "#list", partial: "item", name: "carol")
      wait_for("patches") { events("patched").size == 2 }

      settle
      assert_equal %w[ada bob carol], evaluate("[...document.querySelectorAll('#list li')].map(li => li.textContent)")
      assert_equal %w[ada,bob,carol], seen_states.drop_while { |state| state != "ada,bob,carol" }.uniq,
        "the page dropped an appended item after showing it"
    end
  end

  # The response rendered *after* an append's commit already holds the
  # item whose patch arrived during the fetch: applied again, it must not
  # show twice.
  def test_an_append_already_in_the_resyncs_response_is_not_doubled
    with_frozen_views({ "item.erb" => ITEM }) do
      names = %w[ada]
      serve_with_slow_first_resync(render: :after_hold) do
        %(<ul id="list" data-live-topic="t:1">#{items(names)}</ul>)
      end
      open_racing_page(record: "[...document.querySelectorAll('#list li')].map(li => li.textContent).join(',')")

      names += %w[bob] # committed before the held response is rendered
      @publisher.append("t:1", to: "#list", partial: "item", name: "bob")
      wait_for("patch") { events("patched").size == 1 }

      settle
      assert_equal %w[ada bob], evaluate("[...document.querySelectorAll('#list li')].map(li => li.textContent)")
      assert_equal %w[ada,bob], seen_states.uniq
    end
  end

  # The patches that overtook a response are applied again after its morph:
  # no catch-up fetch, and resynced is the load's, reason "first".
  def test_patches_that_overtake_a_resync_cost_no_extra_fetch
    with_frozen_views({ "status.erb" => STATUS }) do
      value = "v0"
      serve_with_slow_first_resync { %(<div data-live-topic="t:1"><p id="status">#{value}</p></div>) }
      open_racing_page(record: "document.querySelector('#status')?.textContent")

      3.times do |n|
        value = "v#{n + 1}"
        @publisher.patch("t:1", to: "#status", partial: "status", mode: :replace, value: value)
      end
      wait_for("patches") { events("patched").size == 3 }

      settle
      assert_equal "v3", evaluate("document.querySelector('#status').textContent")
      refute_empty events("resynced")
      assert_equal [{ "reason" => "first" }], events("resynced")
      assert_equal %w[v1 v2 v3 v3], seen_states, "a replayed op was reported as a patch"
      assert_equal 2, @pages.page_hits
    end
  end

  private

  # `render:` :before_hold renders the held response when the request
  # comes in (older than what's published during the hold), :after_hold
  # at the end of the hold (newer).
  def serve_with_slow_first_resync(render: :before_hold, &body)
    @pages.serve_by_path do
      held = @pages.page_hits == 2
      sleep IN_FLIGHT if held && render == :after_hold
      [page_html(body.call), held && render == :before_hold ? IN_FLIGHT : 0]
    end
  end

  def items(names) = names.map { |name| %(<li id="item-#{name}">#{name}</li>) }.join

  # Opens the page and returns once its first resync's fetch is on its
  # way. `record:` is the region's state, read on every patched and
  # resynced as an app would, into window.__seen.
  def open_racing_page(record:)
    @page.command("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      window.__seen = [];
      ["patched", "resynced"].forEach(n => document.addEventListener("monk-live:" + n,
        () => window.__seen.push(#{record})));
    JS
    @page.go_to("http://127.0.0.1:#{@pages.port}/page")
    wait_for("subscribed") { events("subscribed").size == 1 }
    wait_for("first resync in flight") { @pages.page_hits == 2 }
    assert_empty events("resynced"), "the resync answered before the patch: no race tested"
  end

  # Past the held response and any catch-up fetch.
  def settle
    wait_for("first resync", timeout: IN_FLIGHT + 5) { events("resynced").any? }
    sleep 1.0
  end

  def seen_states
    evaluate("window.__seen")
  end
end
