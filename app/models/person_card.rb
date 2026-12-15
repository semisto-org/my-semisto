# v2: the person card for the React app, read like the v1 partial
# (`person_cards/_card`): only what the model carries. The role is the hub's
# (admin/member), the groups are the hub's, the local time follows the person's
# time zone in the viewer's time format, and the absence shows while it is
# current or still to come.
class PersonCard
  attr_reader :person, :viewer, :hub

  def initialize(person, viewer:, hub:)
    @person = person
    @viewer = viewer
    @hub = hub
  end

  def as_json(*)
    membership = hub.memberships.find_by(user_id: person.id)
    me = person.id == viewer.id
    {
      id: person.id,
      name: person.full_name,
      display_name: person.display_name,
      avatar_url: avatar_url,
      me: me,
      role: membership && I18n.t("person_card.roles.#{membership.role}"),
      groups: person.groups.where(hub_id: hub.id).order(:name).pluck(:name),
      local_time: local_time,
      away: away,
      pingable: !me && User.pingable_by(viewer, hub).where(id: person.id).exists?
    }
  end

  private

  CHEMINS = Rails.application.routes.url_helpers

  # L'avatar envoyé (comme `shared/_avatar` de la v1), sinon nil : l'écran
  # retombe sur les initiales.
  def avatar_url = self.class.avatar_path(person)

  # Shared with GET /people/faces: the 160 px variant when the image can be
  # resized, else the original.
  def self.avatar_path(user)
    return nil unless user.avatar.attached?
    return CHEMINS.rails_blob_path(user.avatar, only_path: true) unless user.avatar.variable?

    CHEMINS.rails_representation_path(user.avatar_variant, only_path: true)
  end

  def local_time
    zone = ActiveSupport::TimeZone[person.timezone.to_s] if person.timezone.present?
    return nil unless zone

    now = Time.current.in_time_zone(zone)
    I18n.t("person_card.heure_locale", heure: now.strftime(viewer.time_format_pattern), jour: I18n.l(now, format: "%A"))
  end

  def away
    return nil unless person.away_from.present? && person.away_until.present? && person.away_until >= Date.current

    from = I18n.l(person.away_from, format: :short)
    to = I18n.l(person.away_until, format: :short)
    {
      current: person.away?,
      title: person.away? ? I18n.t("person_card.absence.titre") : I18n.t("person_card.absence.prevue", from: from, until: to),
      dates: (I18n.t("person_card.absence.dates", from: from, until: to) if person.away?),
      message: person.away_message.presence
    }
  end
end
