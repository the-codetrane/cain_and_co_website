require "test_helper"
require Rails.root.join("db/migrate/20261230030000_store_show_times_in_utc")

class StoreShowTimesInUtcTest < ActiveSupport::TestCase
  setup { Show.delete_all }

  def create_show(starts_at, source: "bandsintown", ends_at: nil)
    Show.create!(title: "Show", starts_at: starts_at, ends_at: ends_at, source: source, bandsintown_id: (SecureRandom.hex if source == "bandsintown"))
  end

  test "re-reads local times as Central, in winter and summer, and undoes it" do
    winter = create_show(Time.utc(2027, 1, 8, 19), ends_at: Time.utc(2027, 1, 8, 22))
    summer = create_show(Time.utc(2026, 7, 30, 19), source: "manual")
    evening = create_show(Time.utc(2026, 11, 27, 20))
    migration = StoreShowTimesInUtc.new

    migration.up
    assert_equal [ Time.utc(2027, 1, 9, 1), Time.utc(2027, 1, 9, 4) ], winter.reload.values_at(:starts_at, :ends_at)
    assert_equal Time.utc(2026, 7, 31, 0), summer.reload.starts_at
    assert_equal Time.utc(2026, 11, 28, 2), evening.reload.starts_at

    migration.down
    assert_equal [ Time.utc(2027, 1, 8, 19), Time.utc(2027, 1, 8, 22) ], winter.reload.values_at(:starts_at, :ends_at)
    assert_equal Time.utc(2026, 7, 30, 19), summer.reload.starts_at
    assert_equal Time.utc(2026, 11, 27, 20), evening.reload.starts_at
  end

  test "leaves shows from the attendance import alone" do
    imported = [ Time.utc(2025, 5, 18, 1), Time.utc(2025, 2, 2, 2) ].map { |time| create_show(time, source: "manual") }
    StoreShowTimesInUtc.new.up
    assert_equal [ Time.utc(2025, 5, 18, 1), Time.utc(2025, 2, 2, 2) ], imported.map { |show| show.reload.starts_at }
  end
end
