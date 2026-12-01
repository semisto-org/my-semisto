# v2 : « Pour toi », les notifications de la couche perso, tous hubs fusionnés.
#
# Décision du 2026-12-01 (maquette NotificationsV2) : la cloche se noyait sous
# les lignes de Messagerie, les boosts et les rappels d'événements passés, et
# « Tout marquer lu » ne servait à rien. Deux blocs à la place :
#   · « À toi de jouer » : ce qui attend un geste de moi (une mention, un
#     commentaire, un message, une assignation, un check-in). Une ligne reste
#     tant que je ne l'ai pas marquée « Fait » ;
#   · « Du nouveau » : le reste, pour info. Lu dès qu'on l'ouvre, parti seul
#     après 7 jours, « Tout vu » le vide d'un coup, tous hubs.
# Une ligne par fil (le recording) : trois commentaires sur la même tâche font
# une ligne. Hors de « Pour toi » : la Messagerie (elle a son badge), les
# boosts, les rappels, la création et la modification d'un événement.
#
# Aucune règle n'est réécrite : `Notification.outside_messaging` et le hub
# porté par la notification (`in_hub`, nil compris, comme la v1) ; on ne lit
# jamais que les notifications de la personne, et que celles de ses hubs.
class NotificationsPersonnelles
  ACTIONNABLES = %w[mention comment message assignment checkin].freeze
  ECARTEES = %w[boost reminder chat created updated].freeze
  FRAICHEUR = 7.days
  LIGNES_MAX = 50

  attr_reader :user

  def initialize(user)
    @user = user
  end

  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  def as_json(*)
    {
      hubs: hubs.map { |h| { id: h.id, name: h.name } },
      a_toi: lignes(a_toi_scope),
      du_nouveau: lignes(du_nouveau_scope)
    }
  end

  # Ce que « Pour toi » montre, non lu : la base de tout geste « lu ».
  def mes_non_lues
    Notification.where(recipient: user, read_at: nil)
                .where(hub_id: hubs.map(&:id) + [ nil ])
                .outside_messaging
                .where.not(kind: ECARTEES)
  end

  def a_toi_scope = mes_non_lues.where(kind: ACTIONNABLES)
  def du_nouveau_scope = mes_non_lues.where.not(kind: ACTIONNABLES).where(created_at: FRAICHEUR.ago..)

  # Marque lues les notifications nommées (les miennes, de « Pour toi »
  # seulement), ou, sans `ids`, tout « Du nouveau ». Rend le nombre marqué.
  def marquer_lues!(ids: nil)
    portee = ids ? mes_non_lues.where(id: Array(ids).map(&:to_i)) : du_nouveau_scope
    hub_ids = portee.distinct.pluck(:hub_id)
    n = portee.update_all(read_at: Time.current)
    # `update_all` ne rappelle aucun callback : le badge v1 se diffuse ici. Une
    # notification sans hub (projet builder) compte dans le badge de CHAQUE hub.
    concernes = hub_ids.include?(nil) ? hubs : hubs.select { hub_ids.include?(_1.id) }
    concernes.each { Notification.broadcast_count_to(user, _1) }
    n
  end

  private

  def lignes(scope)
    notifs = scope.includes(:actor, recording: :bucket).recent.limit(500).to_a
    notifs.group_by { |n| n.recording_id || "n#{n.id}" }.values.first(LIGNES_MAX).map { |lot| ligne(lot) }
  end

  # `lot` : les notifications d'un même fil, la plus récente d'abord.
  def ligne(lot)
    n = lot.first
    recording = n.recording
    projet = recording&.bucket
    acteurs = lot.filter_map { |x| x.actor&.display_name unless x.kind == "reminder" }.uniq
    {
      ids: lot.map(&:id),
      kind: n.kind,
      phrase: I18n.t("notifications.kinds.#{n.kind}", default: n.kind.humanize),
      acteurs: acteurs.first(3),
      acteurs_total: acteurs.size,
      title: recording&.title,
      recording_id: recording&.id,
      project: projet&.name,
      hub_id: n.hub_id || ([ projet&.hub_id ] & hubs.map(&:id)).first,
      created_at: n.created_at.iso8601,
      count: lot.size
    }
  end
end
