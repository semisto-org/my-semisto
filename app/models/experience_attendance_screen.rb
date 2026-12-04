# v2 : les présences d'une session Semisto Experience, ce que rend
# `MySemisto::ExperienceController#attendance` (`experience/attendance`) : une
# colonne par séance, une ligne par inscrit vivant (son nom seulement). Une
# séance se coche à partir de son jour ; avant, sa colonne reste en lecture.
class ExperienceAttendanceScreen
  def initialize(proposal)
    @proposal = proposal
    @activity = proposal.project
  end

  def entries
    @entries ||= Recording.active.where(recordable_type: "ScheduleEntry", bucket_id: @activity.id)
                          .preload(:recordable).map(&:recordable).sort_by { |e| e.starts_at || Time.current }
  end

  def participants
    @participants ||= ExperienceBroadcast.recipients(@activity).sort_by { |p| p.contact&.nom_civil.to_s.downcase }
  end

  def self.open?(entry) = entry.starts_at.present? && entry.starts_at.to_date <= Date.current

  # Enregistre les cases cochées (« entryId-participantId ») des séances
  # ouvertes ; les séances à venir ne bougent pas.
  def save!(present)
    checked = Array(present).map(&:to_s).to_set
    ActiveRecord::Base.transaction do
      entries.select { |e| self.class.open?(e) }.each do |entry|
        participants.each do |participant|
          record = Attendance.find_or_initialize_by(schedule_entry: entry, participant: participant)
          record.present = checked.include?("#{entry.id}-#{participant.id}")
          record.save! if record.new_record? || record.changed?
        end
      end
    end
  end

  def as_json(*)
    present = Attendance.where(schedule_entry: entries, participant: participants, present: true)
                        .pluck(:schedule_entry_id, :participant_id).to_set
    opened = entries.select { |e| self.class.open?(e) }.map(&:id).to_set
    empty = participants.empty? || entries.empty?
    {
      activity_id: @activity.id,
      title: t("title"),
      subtitle: @activity.name,
      back: { label: I18n.t("my_semisto.experience.messages.back"), href: "/app/member/experience/#{@activity.id}" },
      empty: empty ? t("empty") : nil,
      not_yet: !empty && opened.empty? ? t("not_yet") : nil,
      people_label: I18n.t("my_semisto.experience.registrants.title"),
      entries: entries.map do |e|
        { id: e.id, label: e.starts_at ? I18n.l(e.starts_at.to_date, format: "%-d %b") : "–",
          long_label: e.starts_at ? I18n.l(e.starts_at.to_date, format: "%A %-d %B") : nil, open: self.class.open?(e) }
      end,
      participants: participants.map do |p|
        { id: p.id, name: p.contact&.nom_civil.to_s, present: entries.filter_map { |e| e.id if present.include?([ e.id, p.id ]) } }
      end,
      count: !empty && opened.any? ? t("count", present: present.count { |eid, _| opened.include?(eid) }, total: participants.size * opened.size) : nil,
      save_label: t("save")
    }
  end

  private

  def t(key, **) = I18n.t("my_semisto.experience.attendance.#{key}", **)
end
