# v2 : une activité dans l'Espace formateur, ce que rend
# `MySemisto::TrainerController#show` (`trainer/show`) : l'en-tête, les infos
# générales (dates par séance et leur album, lieux, participant·es
# confirmé·es) et les documents destinés aux participant·es, avec les gestes
# du formateur (dépôt, retrait, album) quand il n'est pas inscrit.
#
# Les documents et les gestes sont ceux de la fiche (`MemberActivityScreen`) :
# une seule écriture des deux pages, comme la v1 partage ses partiels.
class TrainerActivityScreen
  include MySemistoHelper
  include MySemisto::TrainerHelper

  attr_reader :member, :activity

  def initialize(member, activity, impersonation: false)
    @member = member
    @activity = activity
    @impersonation = impersonation
  end

  def as_json(*)
    entries = sessions.map(&:recordable)
    places = trainer_activity_places(activity, entries)
    tools = sheet.trainer_tools
    {
      id: activity.id,
      name: activity.name,
      type: activity.training_type&.name.presence,
      status: { key: activity.academy_status.to_s, label: my_semisto_status_label(activity.academy_status), color: my_semisto_status_color(activity.academy_status) },
      experience_href: experience? ? "/app/member/experience/#{activity.id}" : nil,
      dates: entries.any? ? nil : trainer_activity_dates(activity, entries),
      sessions: sessions.map do |recording|
        entry = recording.recordable
        {
          id: entry.id,
          line: trainer_entry_line(entry),
          title: recording.title.presence && recording.title != activity.name ? recording.title : nil,
          cancelled: entry.cancelled?,
          album_url: entry.cancelled? ? nil : UrlWeb.sure(entry.photo_album_url),
          album_input: tools && !entry.cancelled? ? entry.photo_album_url.to_s : nil
        }
      end,
      places: places,
      seats: {
        confirmed: t("my_semisto.trainer.confirmed", count: seats.taken),
        hint: t("my_semisto.trainer.confirmed_hint"),
        capacity: activity.max_participants.to_i.positive? ? t("my_semisto.trainer.capacity", capacity: activity.max_participants) : nil,
        awaiting: seats.awaiting.positive? ? t("my_semisto.trainer.awaiting", count: seats.awaiting) : nil
      },
      general_documents: (documents_by_session[nil] || []).map { sheet.document_json(_1) },
      session_documents: sessions.filter_map do |recording|
        docs = documents_by_session[recording.recordable.id] || []
        next if docs.empty?
        { session_id: recording.recordable.id, label: "#{t('my_semisto.trainer.show.session_documents')} · #{trainer_entry_line(recording.recordable)}", documents: docs.map { sheet.document_json(_1) } }
      end,
      documents_empty: documents_by_session.values.flatten.empty?,
      trainer_tools: tools,
      cannot_upload: tools || @impersonation ? nil : t("my_semisto.trainer.show.cannot_upload")
    }
  end

  private

  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  def sheet = @sheet ||= MemberActivityScreen.new(member, activity, impersonation: @impersonation)
  def sessions = @sessions ||= MySemisto::AcademySessions.for(activity)
  def seats = @seats ||= ::Academio::SeatCounts.for(activity)
  def documents_by_session = @documents_by_session ||= MySemisto::ActivityDocuments.for(activity).group_by(&:schedule_entry_id)

  # Une session Semisto Experience retenue pour moi : sa page de suivi reste celle d'Experience.
  def experience?
    ExperienceProposal.where(status: "selected", project_id: activity.id,
                             experience_trainer_id: ExperienceTrainer.for_member(member).select(:id)).exists?
  end
end
