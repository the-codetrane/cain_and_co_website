# Pulls the band's events from Bandsintown into the local Show table.
#
# - Upserts upcoming + past events by bandsintown_id (never touches manual shows).
#   Bandsintown's "upcoming" list can lag behind "all" and miss a newly published show,
#   so both are read; where they disagree about an event, "all" wins.
# - Reconciles the UPCOMING window: any synced upcoming show that Bandsintown no
#   longer returns in either list is marked canceled (it was pulled/postponed). Past shows are
#   left untouched so the archive is stable.
#
# Runs on a schedule (see config/recurring.yml) and on demand from the admin.
class SyncBandsintownEventsJob < ApplicationJob
  queue_as :default

  # Transient network errors: let Active Job retry with backoff.
  retry_on BandsintownClient::Error, wait: :polynomially_longer, attempts: 3

  def perform(client: BandsintownClient.new)
    unless client.configured?
      Rails.logger.info("[Bandsintown] skipping sync — not configured")
      return
    end

    payloads = %w[upcoming all].flat_map { |date| client.events(date: date) }
                               .select { |payload| payload["id"].present? }
                               .index_by { |payload| payload["id"].to_s }
    shows = payloads.values.map { |payload| Show.from_bandsintown(payload) }
    seen_ids = payloads.keys
    new_upcoming = shows.select { |show| show.previously_new_record? && show.starts_at.future? }

    canceled = reconcile_upcoming(seen_ids)
    Rails.logger.info("[Bandsintown] synced #{seen_ids.size} events, canceled #{canceled} stale upcoming")

    if new_upcoming.any? && PushSubscription.exists?
      first = new_upcoming.first
      BroadcastPushJob.perform_later(
        title: "New show announced!",
        body: [ first.title, first.location ].compact_blank.join(" – "),
        url: "/shows"
      )
    end
  end

  private

  # Mark synced upcoming shows that no longer appear in the feed as canceled.
  def reconcile_upcoming(seen_ids)
    Show.bandsintown.upcoming.where.not(bandsintown_id: seen_ids)
        .update_all(status: "canceled", updated_at: Time.current)
  end
end
