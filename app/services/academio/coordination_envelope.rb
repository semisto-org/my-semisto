module Academio
  # HOW MUCH THE ACADEMY COULD PAY A COORDINATOR, season by season (Michael,
  # 2026-12-30). A season runs from September to August, like the long courses;
  # an activity belongs to the season of its FIRST day.
  #
  #   available = net result (excl. VAT) − what the common pot and shares take
  #
  # Only FINISHED activities count: a session still to come has cashed its
  # registrations but not paid its costs yet, so its money is shown apart.
  # What the coordination itself costs (fees, equipment given as pay) sits on the
  # pole, on no activity: it is what this figure must fund, never a deduction.
  class CoordinationEnvelope
    FIRST_MONTH = 9

    Row = Data.define(:report, :season, :finished) do
      def revenue_cents = report.revenue_excl_vat_cents
      def expenses_cents = report.expenses_cents
      def net_cents = report.net_cents

      # Common pot, or the trainer's and project's shares of an Experience session.
      def shared_cents
        c = report.contribution
        c.applicable? ? c.basis_net_cents - c.pole_pot_cents : 0
      end

      def available_cents = net_cents - shared_cents
    end

    Season = Data.define(:year, :rows, :over) do
      def label = year && "#{year}-#{year + 1}"
      def finished = rows.select(&:finished)
      def upcoming = rows.reject(&:finished)
    end

    # The season a date falls in, named by the year it starts.
    def self.season_of(date) = date && (date.month >= FIRST_MONTH ? date.year : date.year - 1)

    def initialize(reports, today: Date.current)
      @reports = reports
      @today = today
    end

    def rows
      @rows ||= begin
        Project.preload_academy_session_bounds(@reports.map(&:activity))
        @reports.map do |r|
          Row.new(report: r, season: self.class.season_of(r.activity.academy_first_day), finished: finished?(r))
        end
      end
    end

    def row_for(activity) = (@by_activity ||= rows.index_by { |r| r.report.activity.id })[activity.id]

    # Latest first, the undated activities last; only where money moved.
    def seasons
      @seasons ||= rows.select { |r| r.report.any? }.group_by(&:season)
                       .sort_by { |year, _| -year.to_i }
                       .map { |year, rs| Season.new(year: year, rows: rs, over: year.present? && year < current_year) }
    end

    # The season to open on: the last complete one, the only one that says what a
    # whole year leaves. Before there is one, the latest.
    def default_season = seasons.find { |s| s.over && s.finished.any? } || seasons.first

    private

    def current_year = self.class.season_of(@today)

    # A cancelled activity has nothing left to come, whatever its dates.
    def finished?(report)
      a = report.activity
      a.academy_cancelled? || a.academy_status == "done" || report.contribution.closed? || a.academy_sessions_past?(today: @today)
    end
  end
end
