# v2 : « Mon profil » de l'Espace Membre, ce que rend l'écran My Semisto
# `MySemisto::ProfileController#show` (et son en-tête partagé avec la carte).
#
# Aucune règle n'est réécrite ici : la bio est celle du modèle (`bio_html`,
# HTML réduit à gras et italique), la ville se géocode à l'enregistrement
# (`Member#geocode_city`), le stage n'existe que pour une personne invitée par
# un hub (`internship_invited?`) et « Qui a semé » que pour un membre de
# l'association. Les initiales et la couleur sont les helpers de la v1.
class MemberProfileScreen
  include MySemistoHelper

  # La photo : une image, 5 Mo au plus (la v1 prenait `image/*` sans borne).
  AVATAR_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
  AVATAR_MAX_BYTES = 5.megabytes

  attr_reader :member

  def initialize(member)
    @member = member
  end

  def as_json(*)
    {
      id: member.id,
      name: member.name,
      first_name: member.first_name,
      last_name: member.last_name,
      email: member.email,
      phone: member.phone.presence,
      city: member.city.presence,
      located: member.latitude.present? && member.longitude.present?,
      linkedin_url: member.linkedin_url.presence,
      bio_html: member.bio.present? ? member.bio_html.to_s : "",
      expertise: Array(member.expertise),
      avatar: {
        url: avatar_url,
        initials: my_semisto_initials(member),
        color: my_semisto_avatar_color(member)
      },
      visible_in_directory: member.visible_in_directory?,
      asbl_member: member.asbl_member?,
      internship: internship,
      heroes: heroes
    }
  end

  private

  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  def avatar_url
    return nil unless member.avatar_image.attached?
    Rails.application.routes.url_helpers.rails_blob_path(member.avatar_image, only_path: true)
  end

  # 2026-10-27 : « Je suis disponible pour un stage », pour une personne invitée.
  def internship
    return nil unless member.internship_invited?

    available = member.internship_available?
    since = member.internship_available_since
    {
      available: available,
      status: available && since ? t("internships.profile.status_on", date: l(since.to_date, format: "%-d %B %Y")) : t("internships.profile.status_off"),
      location_missing: !member.located?
    }
  end

  # 2026-11-04 : son prénom dans « Qui a semé » (Food Forest Heroes).
  def heroes
    return nil unless member.asbl_member?

    shown = !member.hide_from_heroes?
    { shown: shown, status: t(shown ? "missions.profile.status_on" : "missions.profile.status_off") }
  end
end
