# v2 : l'Espace formateur de My Semisto, ce que rend `MySemisto::TrainerController#index`
# (`trainer/index`) : les ressources que l'équipe partage (`TrainerResources`,
# un dossier des Docs et fichiers du pôle Academy de chaque hub où je forme),
# puis les activités que j'anime (`TrainerActivities`), à venir puis passées.
#
# Aucune règle n'est réécrite : les dates et les lieux sont ceux de
# `MySemisto::TrainerHelper`, les places confirmées celles de
# `Academio::SeatCounts`. Un fichier partagé se télécharge par son lien signé
# (ce que fait `TrainerController#resource` après le même contrôle d'accès).
class TrainerSpaceScreen
  include MySemistoHelper
  include MySemisto::TrainerHelper

  URLS = Rails.application.routes.url_helpers

  attr_reader :member

  def initialize(user, impersonation: false, today: Date.current)
    @member = MemberActor.of(user)
    @impersonation = impersonation
    @today = today
  end

  def not_found? = member.nil?

  # Réservé aux membres de l'association (`require_asbl_member!`), sauf en prise d'identité.
  def allowed? = @impersonation || member.asbl_member?

  # Pas formateur : 404 (`require_trainer!`).
  def trainer? = trainer_activities.any?

  def as_json(*)
    activities = trainer_activities.all
    ids = activities.map(&:id)
    entries = ids.index_with { [] }
    MySemisto::AcademySessions.for_many(ids).each { |r| entries[r.bucket_id] << r.recordable }
    seats = ::Academio::SeatCounts.by_activity(ids)
    upcoming, past = activities.partition { |a| (last_day(a, entries[a.id]) || @today) >= @today }

    {
      resources: resources,
      several_hubs: hub_ids.size > 1,
      sections: [
        [ :upcoming, upcoming.sort_by { |a| first_day(a, entries[a.id]) || Date.new(9999) } ],
        [ :past, past.sort_by { |a| last_day(a, entries[a.id]) }.reverse ]
      ].filter_map do |key, list|
        next if list.empty?
        {
          key: key.to_s,
          label: t("my_semisto.trainer.sections.#{key}"),
          count: t("my_semisto.academy.count", count: list.size),
          activities: list.map { card(_1, entries[_1.id], seats[_1.id]) }
        }
      end
    }
  end

  private

  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  def trainer_activities = @trainer_activities ||= MySemisto::TrainerActivities.for(member)
  def hub_ids = @hub_ids ||= trainer_activities.hub_ids

  def card(activity, entries, seats)
    places = trainer_activity_places(activity, entries)
    {
      id: activity.id,
      name: activity.name,
      type: activity.training_type&.name.presence,
      status: { key: activity.academy_status.to_s, label: my_semisto_status_label(activity.academy_status), color: my_semisto_status_color(activity.academy_status) },
      dates: trainer_activity_dates(activity, entries),
      sessions: entries.any? ? t("my_semisto.trainer.seances", count: entries.size) : nil,
      place: places.first,
      confirmed: t("my_semisto.trainer.confirmed", count: seats&.taken.to_i),
      href: "/app/member/trainer/#{activity.id}"
    }
  end

  # Par hub où je forme, les fichiers et liens du dossier partagé, rangés par sous-dossier.
  def resources
    hub_ids.filter_map do |hub_id|
      hub = Hub.find(hub_id)
      items = MySemisto::TrainerResources.new(hub).items
      next if items.empty?
      {
        hub: t("my_semisto.trainer.resources.in_hub", hub: hub.name),
        folders: items.group_by(&:folder).map do |folder, group|
          { title: folder&.title, items: group.map { resource(_1.recording) } }
        end
      }
    end
  end

  def resource(recording)
    upload = recording.recordable_type == "Upload"
    file = upload ? recording.recordable.file : nil
    {
      id: recording.id,
      name: recording.title.presence || file&.filename.to_s,
      kind: upload ? "file" : "link",
      href: upload ? (file&.attached? ? URLS.rails_blob_path(file, disposition: "attachment", only_path: true) : nil) : UrlWeb.sure(recording.recordable.url)
    }
  end

  def first_day(activity, entries)
    entries.filter_map { |e| e.starts_at&.to_date }.min || activity.starts_on
  end

  def last_day(activity, entries)
    entries.filter_map { |e| (e.ends_at || e.starts_at)&.to_date }.max || activity.ends_on || activity.starts_on
  end
end
