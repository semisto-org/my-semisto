# v2 : « Mes activités » de l'Espace Membre, ce que rend l'écran My Semisto
# `MySemisto::AcademyController#index` (et son partiel `academy/_activity_card`).
#
# Aucune règle n'est réécrite ici : les activités lisibles sont celles de
# `MySemisto::AccessibleActivities` (inscriptions, animations et accès accordés,
# tous hubs), rangées par `my_semisto_group_activities` (En cours, À venir,
# Passées) ; les compteurs de sessions, de documents et d'album sont ceux de la
# v1. Un formateur sans inscription n'a rien à faire ici : la v1 l'envoie sur
# l'Espace formateur, l'écran React aussi (`trainer_space`).
# La fiche d'une activité n'est pas encore portée : la carte mène au portail v1.
class MemberActivitiesScreen
  include MySemistoHelper

  SECTIONS = { ongoing: "#EF9B0D", upcoming: "#2D6A4F", past: "#5B5781" }.freeze

  attr_reader :member

  def initialize(user, impersonation: false, today: Date.current)
    @member = user.member
    @impersonation = impersonation
    @today = today
  end

  def not_found? = member.nil?

  # Réservé aux membres de l'association (`require_asbl_member!`), sauf en prise d'identité.
  def allowed? = @impersonation || member.asbl_member?

  def as_json(*)
    trainer_only = MySemisto::TrainerActivities.for(member).any? && !accessible.beyond_training_any?
    return { trainer_space: "/my/trainer", sections: [], whatsapp_url: whatsapp_url } if trainer_only

    activities = accessible.all
    ids = activities.map(&:id)
    sessions = MySemisto::AcademySessions.counts_for(ids)
    documents = MySemisto::ActivityDocuments.counts_for(ids)
    albums = MySemisto::ActivityAlbums.flags_for(ids)
    groups = my_semisto_group_activities(activities, @today)

    {
      trainer_space: nil,
      whatsapp_url: whatsapp_url,
      sections: SECTIONS.filter_map do |key, color|
        list = groups[key]
        next if list.empty?
        {
          key: key.to_s,
          label: t("my_semisto.academy.sections.#{key}"),
          color: color,
          activities: list.map { card(_1, sessions[_1.id].to_i, documents[_1.id].to_i, albums[_1.id].present?) }
        }
      end
    }
  end

  private

  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  def accessible = @accessible ||= MySemisto::AccessibleActivities.for(member)

  def whatsapp_url = my_semisto_whatsapp_url(t("my_semisto.whatsapp.message_generic"))

  def card(activity, session_count, document_count, album)
    {
      id: activity.id,
      name: activity.name,
      type: activity.training_type&.name.presence,
      status: {
        key: activity.academy_status.to_s,
        label: my_semisto_status_label(activity.academy_status),
        color: my_semisto_status_color(activity.academy_status)
      },
      dates: my_semisto_date_range(activity.academy_first_day, activity.academy_last_day),
      sessions: session_count.positive? ? t("my_semisto.academy.sessions_count", count: session_count) : nil,
      documents: document_count.positive? ? t("my_semisto.academy.documents.count", count: document_count) : nil,
      album: album,
      href: "/my/academy/#{activity.id}"
    }
  end
end
