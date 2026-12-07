require_relative "test_helper"
require "monk/persistence/pg/model"

class PersistenceModelTest < Minitest::Test
  include PersistenceTestHelpers

  DB_NAME = :persistence_model_test_db

  class Widget < Monk::Persistence::Pg::Model
    self.db_name = DB_NAME
    self.table_name = "widgets"
  end

  def setup
    Monk::Persistence::Pg.reset!
    skip_unless_postgres_available
    Monk::Persistence::Pg.register(DB_NAME, **pg_test_opts)
    Monk::Persistence::Pg.checkout(DB_NAME) do |conn|
      drop_table_if_exists(conn, "widgets")
      conn.exec(
        "CREATE TABLE widgets (id SERIAL PRIMARY KEY, name TEXT NOT NULL, quantity INTEGER NOT NULL DEFAULT 0, " \
        "claimed_by TEXT, seen_at TIMESTAMPTZ)",
      )
    end
  end

  def teardown
    Monk::Persistence::Pg.checkout(DB_NAME) { |conn| drop_table_if_exists(conn, "widgets") } if postgres_available?
    Monk::Persistence::Pg.reset!
  end

  def test_create_inserts_and_returns_the_row_as_a_symbol_keyed_hash
    row = Widget.create(name: "bolt", quantity: 10)

    assert_kind_of Integer, row[:id]
    assert_equal "bolt", row[:name]
    assert_equal 10, row[:quantity]
  end

  def test_find_returns_the_row_matching_the_id
    created = Widget.create(name: "nut", quantity: 3)

    found = Widget.find(created[:id])

    assert_equal created, found
  end

  def test_find_returns_nil_when_no_row_matches
    assert_nil Widget.find(999_999)
  end

  def test_find_all_returns_rows_in_the_same_order_as_the_given_ids
    a = Widget.create(name: "bolt", quantity: 1)
    b = Widget.create(name: "nut", quantity: 5)

    assert_equal [b, a], Widget.find_all([b[:id], a[:id]])
  end

  def test_find_all_returns_nil_in_place_of_a_missing_id
    a = Widget.create(name: "bolt", quantity: 1)

    assert_equal [a, nil], Widget.find_all([a[:id], 999_999])
  end

  def test_find_all_repeats_a_row_for_a_duplicated_id
    a = Widget.create(name: "bolt", quantity: 1)

    assert_equal [a, a], Widget.find_all([a[:id], a[:id]])
  end

  def test_find_all_with_an_empty_array_returns_an_empty_array_without_querying
    assert_equal [], Widget.find_all([])
  end

  def test_create_all_inserts_every_row_in_one_call_and_returns_them
    rows = Widget.create_all([
      { name: "bolt", quantity: 1 },
      { name: "nut", quantity: 5 },
    ])

    assert_equal(%w[bolt nut], rows.map { |r| r[:name] })
    assert_equal([1, 5], rows.map { |r| r[:quantity] })
    assert(rows.all? { |r| r[:id].is_a?(Integer) })
    assert_equal rows.map { |r| r[:id] }.uniq.size, rows.size
  end

  def test_create_all_with_an_empty_array_returns_an_empty_array_without_querying
    assert_equal [], Widget.create_all([])
  end

  def test_create_all_raises_when_rows_have_different_columns
    error = assert_raises(ArgumentError) do
      Widget.create_all([{ name: "bolt", quantity: 1 }, { name: "nut" }])
    end

    assert_match(/same columns/, error.message)
  end

  def test_create_all_accepts_rows_with_the_same_columns_in_a_different_order
    rows = Widget.create_all([
      { name: "bolt", quantity: 1 },
      { quantity: 5, name: "nut" },
    ])

    assert_equal(%w[bolt nut], rows.map { |r| r[:name] })
    assert_equal([1, 5], rows.map { |r| r[:quantity] })
  end

  def test_create_all_rejects_a_malicious_column_name_rather_than_interpolating_it
    error = assert_raises(PG::Error) { Widget.create_all([{ %(name; DROP TABLE widgets;--) => "x" }]) }

    refute_nil error
    row = Widget.create(name: "still here", quantity: 1)
    assert_equal "still here", row[:name]
  end

  def test_create_rejects_a_malicious_column_name_rather_than_interpolating_it
    error = assert_raises(PG::Error) { Widget.create(%(name; DROP TABLE widgets;--) => "x") }

    refute_nil error
    row = Widget.create(name: "still here", quantity: 1)
    assert_equal "still here", row[:name]
  end

  def test_concurrent_creates_from_sibling_threads_never_corrupt_a_write
    names = (1..8).map { |i| "widget-#{i}" }

    threads = names.map { |name| Thread.new { Widget.create(name: name, quantity: 1) } }
    rows = threads.map(&:value)

    assert_equal names.sort, rows.map { |r| r[:name] }.sort
    assert_equal names.size, rows.map { |r| r[:id] }.uniq.size
  end

  def test_where_returns_only_rows_matching_all_conditions
    Widget.create(name: "bolt", quantity: 10)
    match = Widget.create(name: "bolt", quantity: 5)
    Widget.create(name: "nut", quantity: 5)

    rows = Widget.where(name: "bolt", quantity: 5)

    assert_equal [match], rows
  end

  def test_where_returns_an_empty_array_when_nothing_matches
    Widget.create(name: "bolt", quantity: 10)

    assert_equal [], Widget.where(name: "does-not-exist")
  end

  def test_where_with_no_conditions_returns_all_rows
    a = Widget.create(name: "bolt", quantity: 10)
    b = Widget.create(name: "nut", quantity: 5)

    rows = Widget.where({})

    assert_equal([a, b].sort_by { |r| r[:id] }, rows.sort_by { |r| r[:id] })
  end

  def test_where_with_a_comparison_operator_matches_rows_past_the_bound
    Widget.create(name: "bolt", quantity: 1)
    b = Widget.create(name: "nut", quantity: 5)
    c = Widget.create(name: "screw", quantity: 10)

    rows = Widget.where(quantity: { gt: 1 })

    assert_equal([b, c].sort_by { |r| r[:id] }, rows.sort_by { |r| r[:id] })
  end

  def test_where_with_multiple_operators_on_one_column_ands_them_together
    Widget.create(name: "bolt", quantity: 1)
    b = Widget.create(name: "nut", quantity: 5)
    Widget.create(name: "screw", quantity: 10)

    rows = Widget.where(quantity: { gte: 5, lt: 10 })

    assert_equal [b], rows
  end

  def test_where_with_an_unsupported_operator_raises
    error = assert_raises(ArgumentError) { Widget.where(quantity: { like: "5" }) }

    assert_match(/like/, error.message)
  end

  def test_where_with_an_array_condition_matches_any_value_in_it
    a = Widget.create(name: "bolt", quantity: 1)
    Widget.create(name: "nut", quantity: 5)
    c = Widget.create(name: "screw", quantity: 10)

    rows = Widget.where(quantity: [1, 10])

    assert_equal([a, c].sort_by { |r| r[:id] }, rows.sort_by { |r| r[:id] })
  end

  # The list goes to Postgres as one array literal: values with the
  # array syntax's own characters must still match exactly, and a nil
  # item matches nothing, as it did in an IN list.
  def test_where_with_an_array_condition_matches_values_that_need_quoting
    names = ["a,b", 'say "hi"', "back\\slash", "{x}", "NULL", "", " padded "]
    created = names.map { |name| Widget.create(name: name) }
    Widget.create(name: "other")

    rows = Widget.where(name: names + [nil])

    assert_equal(created.sort_by { |r| r[:id] }, rows.sort_by { |r| r[:id] })
  end

  def test_where_with_an_empty_array_condition_matches_no_rows
    Widget.create(name: "bolt", quantity: 1)

    assert_equal [], Widget.where(quantity: [])
  end

  def test_where_with_order_sorts_the_results
    a = Widget.create(name: "bolt", quantity: 1)
    b = Widget.create(name: "nut", quantity: 5)
    c = Widget.create(name: "screw", quantity: 10)

    assert_equal [a, b, c], Widget.where({}, order: :quantity)
    assert_equal [c, b, a], Widget.where({}, order: { quantity: :desc })
  end

  def test_where_with_an_invalid_order_direction_raises
    error = assert_raises(ArgumentError) { Widget.where({}, order: { quantity: :sideways }) }

    assert_match(/sideways/, error.message)
  end

  def test_where_with_limit_caps_the_number_of_rows
    Widget.create(name: "bolt", quantity: 1)
    Widget.create(name: "nut", quantity: 5)
    Widget.create(name: "screw", quantity: 10)

    rows = Widget.where({}, order: :quantity, limit: 2)

    assert_equal([1, 5], rows.map { |r| r[:quantity] })
  end

  def test_where_with_a_non_integer_limit_raises
    error = assert_raises(ArgumentError) { Widget.where({}, limit: "2") }

    assert_match(/limit/, error.message)
  end

  def test_where_combines_operators_order_and_limit_for_a_history_style_query
    Widget.create(name: "bolt", quantity: 1)
    b = Widget.create(name: "nut", quantity: 5)
    c = Widget.create(name: "screw", quantity: 10)
    Widget.create(name: "washer", quantity: 20)

    rows = Widget.where({ id: { gt: b[:id] - 1 } }, order: :id, limit: 2)

    assert_equal([b[:id], c[:id]], rows.map { |r| r[:id] })
  end

  def test_update_returns_the_updated_row
    created = Widget.create(name: "bolt", quantity: 10)

    updated = Widget.update(created[:id], quantity: 20)

    assert_equal 20, updated[:quantity]
    assert_equal "bolt", updated[:name]
    assert_equal created[:id], updated[:id]
  end

  # Parameters go to Postgres as text. A Time sent through Time#to_s
  # lost its fraction of a second, so a stored time was cut to the whole
  # second; Monk encodes a Time with its microseconds instead.
  AT = Time.at(1_765_100_000, 123_456, :usec)

  def test_a_time_keeps_its_microseconds_on_create_and_update
    row = Widget.create(name: "bolt", seen_at: AT)

    assert_equal AT, row[:seen_at]
    later = Time.at(1_765_100_000, 123_457, :usec)
    assert_equal later, Widget.update(row[:id], seen_at: later)[:seen_at]
  end

  def test_a_time_compares_to_the_microsecond_in_where
    Widget.create(name: "first", seen_at: AT)
    Widget.create(name: "second", seen_at: Time.at(1_765_100_000, 123_957, :usec))

    assert_equal(["second"], Widget.where(seen_at: { gt: AT }).map { |row| row[:name] })
  end

  def test_a_time_keeps_its_microseconds_in_a_raw_query
    value = Monk::Persistence::Pg.checkout(DB_NAME) { |conn| conn.exec_params("SELECT $1::timestamptz AS t", [AT]) }

    assert_equal AT, value.first["t"]
  end

  def test_update_returns_nil_when_the_id_does_not_exist
    assert_nil Widget.update(999_999, quantity: 1)
  end

  def test_delete_removes_the_row_and_returns_true
    created = Widget.create(name: "bolt", quantity: 10)

    assert Widget.delete(created[:id])
    assert_nil Widget.find(created[:id])
  end

  def test_delete_returns_false_when_the_id_does_not_exist
    refute Widget.delete(999_999)
  end

  def test_claim_updates_and_returns_the_row_when_a_nil_condition_matches_an_actual_null_column
    created = Widget.create(name: "bolt", quantity: 10)

    claimed = Widget.claim({ id: created[:id], claimed_by: nil }, claimed_by: "worker-1")

    refute_nil claimed
    assert_equal "worker-1", claimed[:claimed_by]
    assert_equal created[:id], claimed[:id]
  end

  def test_claim_second_sequential_claim_of_an_already_claimed_row_returns_nil
    created = Widget.create(name: "bolt", quantity: 10)

    first = Widget.claim({ id: created[:id], claimed_by: nil }, claimed_by: "worker-1")
    second = Widget.claim({ id: created[:id], claimed_by: nil }, claimed_by: "worker-2")

    refute_nil first
    assert_nil second
    assert_equal "worker-1", Widget.find(created[:id])[:claimed_by]
  end
end
