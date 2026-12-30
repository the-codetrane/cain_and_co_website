require "test_helper"

class SyncBandsintownEventsJobTest < ActiveJob::TestCase
  # Minimal stand-in for BandsintownClient.
  class FakeClient
    # Bandsintown's "all" normally holds everything; pass it to make the lists disagree.
    def initialize(upcoming: [], past: [], all: upcoming + past, configured: true)
      @lists = { "upcoming" => upcoming, "past" => past, "all" => all }
      @configured = configured
    end

    def configured? = @configured
    def events(date:) = @lists.fetch(date)
  end

  def event(id, when_at, title: "Show #{id}")
    {
      "id" => id, "title" => title, "datetime" => when_at.iso8601,
      "venue" => { "name" => "Venue #{id}", "city" => "City" },
      "url" => "https://bandsintown.com/e/#{id}"
    }
  end

  setup { Show.delete_all }

  test "no-ops when client is not configured" do
    assert_no_difference -> { Show.count } do
      SyncBandsintownEventsJob.new.perform(client: FakeClient.new(configured: false))
    end
  end

  test "upserts upcoming and past events" do
    client = FakeClient.new(
      upcoming: [ event("10", 5.days.from_now) ],
      past: [ event("9", 5.days.ago) ]
    )
    SyncBandsintownEventsJob.new.perform(client: client)

    assert_equal 2, Show.count
    assert_equal 1, Show.upcoming.count
    assert_equal 1, Show.past.count
  end

  test "cancels upcoming shows that disappear from the feed" do
    SyncBandsintownEventsJob.new.perform(
      client: FakeClient.new(upcoming: [ event("10", 5.days.from_now) ])
    )
    assert_equal "active", Show.find_by(bandsintown_id: "10").status

    # Next sync no longer returns event 10.
    SyncBandsintownEventsJob.new.perform(client: FakeClient.new(upcoming: []))
    assert_equal "canceled", Show.find_by(bandsintown_id: "10").status
  end

  test "picks up a show that Bandsintown's upcoming list is missing" do
    client = FakeClient.new(upcoming: [ event("10", 5.days.from_now) ],
                            all: [ event("10", 5.days.from_now), event("11", 6.days.from_now) ])
    SyncBandsintownEventsJob.new.perform(client: client)

    assert_equal %w[10 11], Show.upcoming.pluck(:bandsintown_id)
  end

  test "keeps a show that only the upcoming list has, and prefers all's details" do
    client = FakeClient.new(upcoming: [ event("10", 5.days.from_now), event("11", 6.days.from_now, title: "Old") ],
                            all: [ event("11", 6.days.from_now, title: "New") ])
    2.times { SyncBandsintownEventsJob.new.perform(client: client) }

    assert_equal %w[10 11], Show.upcoming.pluck(:bandsintown_id)
    assert_equal "New", Show.find_by(bandsintown_id: "11").title
  end

  test "announces new upcoming shows but not new past ones" do
    PushSubscription.stub(:exists?, true) do
      assert_no_enqueued_jobs(only: BroadcastPushJob) do
        SyncBandsintownEventsJob.new.perform(client: FakeClient.new(past: [ event("9", 5.days.ago) ]))
      end
      assert_enqueued_jobs(1, only: BroadcastPushJob) do
        SyncBandsintownEventsJob.new.perform(client: FakeClient.new(all: [ event("11", 6.days.from_now) ]))
      end
    end
  end

  test "does not touch manual shows" do
    manual = Show.create!(title: "Manual", starts_at: 3.days.from_now, source: "manual")
    SyncBandsintownEventsJob.new.perform(client: FakeClient.new(upcoming: []))
    assert_equal "active", manual.reload.status
  end
end
