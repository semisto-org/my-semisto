module Academio
  # Where registrations come from, over all the activities given (Reporting › Canaux).
  # A person may tick several channels, so shares are out of the people who ANSWERED
  # and can add up to more than 100 %. Cancelled registrations do not count, as on
  # the session's « Réponses » page.
  class ReferralReport
    # `activities`: the relation of academy projects the caller may read.
    def initialize(activities)
      @activities = activities
    end

    def asked = rows.size
    def answered = answers.size
    def unanswered = asked - answered

    def channels
      counts = answers.flat_map(&:first).tally
      ReferralChannel::KEYS.map do |key|
        count = counts.fetch(key, 0)
        { key: key, label: ReferralChannel.label(key), count: count, share: (count.to_f / answered if answered.positive?) }
      end
    end

    # The « Autre » texts, grouped whatever their case, most frequent first.
    def others
      answers.filter_map { |_, text| text.presence }
             .group_by(&:downcase).values
             .map { |texts| { text: texts.first, count: texts.size } }
             .sort_by { |o| [ -o[:count], o[:text].downcase ] }
    end

    private

    def answers = @answers ||= rows.select { |channels, _| channels.any? }

    def rows
      @rows ||= Participant.joins(:recording)
                           .where(recordings: { bucket_id: @activities.select(:id), status: %w[active archived] })
                           .where.not(status: "cancelled")
                           .where.not(referral_channels: nil)
                           .order(:id)
                           .pluck(:referral_channels, :referral_other)
    end
  end
end
