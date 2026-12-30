# Show times were entered and synced as local (Central) times but saved as if they were UTC,
# so a 7pm show counted as over at 1pm. Re-read those as Central now that config.time_zone is.
#
# Shows created by AttendanceImport were already saved correctly, always at 8pm Central, so
# they're skipped. Read as UTC they're at 1 or 2am, which no show entered by hand would be.
class StoreShowTimesInUtc < ActiveRecord::Migration[8.1]
  ZONE = "America/Chicago"

  class Show < ActiveRecord::Base
    self.table_name = "shows"
  end

  def up
    shift { |time| ActiveSupport::TimeZone[ZONE].local_to_utc(time.utc) }
  end

  def down
    shift { |time| Time.utc(*time.in_time_zone(ZONE).to_a.first(6).reverse) }
  end

  private

  def shift
    Show.find_each do |show|
      next if imported?(show)

      show.update_columns(starts_at: yield(show.starts_at), ends_at: show.ends_at && yield(show.ends_at))
    end
  end

  # Undoing also skips manual shows entered by hand at 8pm, which look the same by then.
  def imported?(show)
    show.source == "manual" && show.starts_at.in_time_zone(ZONE).strftime("%H:%M") == "20:00"
  end
end
