# v2 : « Pour toi », les notifications de la couche perso, tous hubs fusionnés.
#
# Décision du 2026-12-01 (maquette NotificationsV2) : la cloche se noyait sous
# les lignes de Messagerie, les boosts et les rappels d'événements passés, et
# « Tout marquer lu » ne servait à rien. Deux blocs à la place :
#   · « À toi de jouer » : ce qui attend un geste de moi (une mention, un
#     commentaire, un message, une assignation, un check-in, un point proposé
#     pour une réunion, l'appel aux points d'une réunion, une demande livrée
#     qui attend mon « c'est réglé »). Une ligne reste tant que je ne l'ai pas
#     marquée « Fait » ;
#   · « Du nouveau » : le reste, pour info. Lu dès qu'on l'ouvre, parti seul
#     après 7 jours, « Tout vu » le vide d'un coup, tous hubs (et marque lu ce
#     qui avait déjà quitté l'écran, pour que le badge v1 ne gonfle pas).
# Une ligne par fil (le recording) : trois commentaires sur la même tâche font
# une ligne. Hors de « Pour toi » : la Messagerie (elle a son badge), les
# boosts, les rappels, la création et la modification d'un événement.
#
# Aucune règle n'est réécrite : `Notification.outside_messaging` et le hub
# porté par la notification (`in_hub`, nil compris, comme la v1) ; on ne lit
# jamais que les notifications de la personne, et que celles de ses hubs.
class NotificationsPersonnelles
  ACTIONNABLES = %w[mention comment message assignment checkin agenda_proposal meeting_topics].freeze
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

  # L'HISTORIQUE d'UN hub (v1 `notifications#index`, #1083) : « Nouveautés pour
  # toi » (non lues) et « Précédentes » (lues), 100 lignes chacune, les plus
  # récentes d'abord. Contrairement à « Pour toi », une ligne par notification
  # (pas par fil), le hub est celui qu'on regarde, rien n'est écarté sauf la
  # Messagerie (elle a son badge, comme en v1 : `outside_messaging`). Toujours
  # MES notifications, dans CE hub (plus celles sans hub, comme `in_hub`).
  HISTORIQUE_MAX = 100

  def historique(hub)
    base = Notification.where(recipient: user).in_hub(hub).outside_messaging
                       .includes(:actor, recording: [ :bucket, :recordable ]).recent
    {
      hub: { id: hub.id, name: hub.name },
      nouveautes: base.unread.limit(HISTORIQUE_MAX).map { |n| ligne_historique(n) },
      precedentes: base.read.limit(HISTORIQUE_MAX).map { |n| ligne_historique(n) }
    }
  end

  # Ce que « Pour toi » montre, non lu : la base de tout geste « lu ».
  def mes_non_lues
    Notification.where(recipient: user, read_at: nil)
                .where(hub_id: hubs.map(&:id) + [ nil ])
                .outside_messaging
                .where.not(kind: ECARTEES)
  end

  # Une demande livrée demande « dis-nous si c'est réglé » (ISC-1161) : elle
  # attend un geste, comme une mention.
  def a_toi_scope
    livrees = Recording.where(recordable_type: "BuilderRequest", recordable_id: BuilderRequest.where(status: "delivered").select(:id))
    mes_non_lues.where(kind: ACTIONNABLES)
                .or(mes_non_lues.where(kind: "builder_status", recording_id: livrees.select(:id)))
  end

  # Tout ce qui n'attend pas de geste, sans limite d'âge.
  def pour_info_scope = mes_non_lues.where.not(id: a_toi_scope.select(:id))
  def du_nouveau_scope = pour_info_scope.where(created_at: FRAICHEUR.ago..)

  # Marque lues les notifications nommées (les miennes, de « Pour toi »
  # seulement) et le reste de leur fil dans le même bloc : une ligne n'en
  # montre que les 500 plus récentes, « Fait » vaut pour tout le fil. Sans
  # `ids`, tout ce qui n'attend pas de geste (« Tout vu »). Rend le nombre marqué.
  def marquer_lues!(ids: nil)
    portee = ids ? Notification.where(id: fils_de(Array(ids).map(&:to_i))) : pour_info_scope
    hub_ids = portee.distinct.pluck(:hub_id)
    n = portee.update_all(read_at: Time.current)
    # `update_all` ne rappelle aucun callback : le badge v1 se diffuse ici. Une
    # notification sans hub (projet builder) compte dans le badge de CHAQUE hub.
    concernes = hub_ids.include?(nil) ? hubs : hubs.select { hub_ids.include?(_1.id) }
    concernes.each { Notification.broadcast_count_to(user, _1) }
    n
  end

  private

  def fils_de(ids)
    [ a_toi_scope, pour_info_scope ].flat_map do |bloc|
      choisies = bloc.where(id: ids)
      fils = choisies.where.not(recording_id: nil).distinct.pluck(:recording_id)
      choisies.pluck(:id) + bloc.where(recording_id: fils).pluck(:id)
    end.uniq
  end

  def lignes(scope)
    notifs = scope.includes(:actor, recording: [ :bucket, :recordable ]).recent.limit(500).to_a
    notifs.group_by { |n| n.recording_id || "n#{n.id}" }.values.first(LIGNES_MAX).map { |lot| ligne(lot) }
  end

  # `lot` : les notifications d'un même fil, la plus récente d'abord.
  def ligne(lot)
    n = lot.first
    recording = n.recording
    projet = recording&.bucket
    phrase = I18n.t("notifications.kinds.#{n.kind}", default: n.kind.humanize)
    # Seul sur la ligne (une archive que j'ai demandée) : la phrase sans sujet.
    if lot.all? { _1.actor_id == user.id }
      phrase = I18n.t("notifications.sans_sujet.#{n.kind}", default: phrase)
    end
    # Une phrase qui commence par une majuscule n'a pas de sujet (« La
    # transcription est prête : ») ; on ne se nomme jamais soi-même.
    acteurs = if phrase.match?(/\A[[:upper:]]/) then []
    else lot.filter_map { |x| x.actor&.display_name unless x.actor_id == user.id }.uniq
    end
    {
      ids: lot.map(&:id),
      kind: n.kind,
      phrase: acteurs.size > 1 ? au_pluriel(phrase) : phrase,
      complement: complement(n),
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

  # Une ligne d'historique : la ligne de « Pour toi » (un lot d'une seule
  # notification) et ce qu'il faut pour agir dessus : son id, lue ou non, son
  # groupe (le projet, comme « Nouveautés pour toi » en v1).
  def ligne_historique(n)
    ligne([ n ]).merge(id: n.id, lue: n.read?, groupe: n.group_key, arretable: n.recording_id.present?,
                       indice: indice(n), brief: brief(n))
  end

  # Le petit texte sous la ligne (`shared/_notification_item`) : la cause d'un
  # échec de transcription ou le geste qui reste, l'appel à sujets d'une
  # réunion, la note d'une demande qui n'est pas refusée (le refus la porte déjà
  # dans le complément). Dérivé à l'affichage, jamais copié.
  def indice(n)
    h = ApplicationController.helpers
    h.notification_transcript_hint(n).presence ||
      h.notification_upload_transcript_hint(n).presence ||
      (I18n.t("meeting_topics.invite") if n.kind == "meeting_topics") ||
      note_de_demande(n)
  end

  def note_de_demande(n)
    return nil unless n.kind == "builder_status"

    a = ApplicationController.helpers.builder_status_notification(n)
    return nil if a.nil? || a[:reopened] || a[:declined] || a[:note].blank?

    "« #{a[:note]} »"
  end

  # Le rappel J-5 enrichi d'une réunion : la phrase et le lien vers l'ordre du
  # jour de l'événement, ou nil.
  def brief(n)
    h = ApplicationController.helpers
    b = h.notification_meeting_brief(n) or return nil
    { phrase: h.meeting_brief_sentence(b),
      url: Rails.application.routes.url_helpers.schedule_entry_path(n.recording, anchor: "ordre-du-jour") }
  end

  # « Julie et Tom ont commenté » : les phrases de `notifications.kinds` sont
  # écrites pour un seul sujet.
  PLURIELS = { /\A(t')?a / => "\\1ont ", /\Ate demande / => "te demandent ", /\Apropose / => "proposent ", /\Aprépare / => "préparent " }.freeze
  def au_pluriel(phrase)
    PLURIELS.reduce(phrase) { |p, (motif, remplacement)| p.sub(motif, remplacement) }
  end

  # Ce que la v1 dit après le titre (`shared/_notification_item`) : le statut
  # d'une demande, le motif d'une annulation.
  def complement(n)
    case n.kind
    when "builder_status"
      a = ApplicationController.helpers.builder_status_notification(n) or return nil
      texte = a[:reopened] ? I18n.t("notifications.complements.reopened") : I18n.t("notifications.complements.builder_status", status: a[:status])
      texte += " : #{a[:note]}" if a[:declined] && a[:note]
      texte += ". #{I18n.t('builder.resolution.ask')}" if a[:delivered]
      texte
    when "cancelled"
      motif = n.recording&.recordable.try(:cancellation_reason).presence
      motif && "(#{motif})"
    end
  end
end
