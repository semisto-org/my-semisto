# v2, l'accueil unique de My Semisto (décision Michael, 2026-11-30) : UNE page
# pour tout le monde, qui s'adapte à ce que la personne fait. Cinq blocs, dans
# l'ordre « agir, s'informer, soi » validé le 2026-11-30 :
#
#   1. agir     , ce qui t'attend : messages non lus, tâches du jour, mentions ;
#   2. semaine  , tes événements des sept prochains jours ;
#   3. projets  , ce qui a bougé dans les projets dont tu fais partie ;
#   4. hub      , la vie du hub : la dernière « Nouvelles du mois » ;
#   5. toi      , ton espace : tes Semos.
#
# Un bloc vide n'est pas envoyé vide : il est `nil`, et l'écran ne le montre pas.
#
# Multi-hubs (décision 2026-11-30) : la couche perso n'a PAS de hub courant.
# Tout est fusionné, chaque ligne porte son `hub_id`. Chaque mesure réemploie
# la règle que l'écran v1 applique déjà, hub par hub (`MyTasksQuery`,
# `UnreadTally`, `Recording.visible_to`, `NouvellesDuMois`) : rien n'est
# recompté autrement ici.
module Accueil
  class Personnel
    # Maquette validée le 2026-11-30 : jamais la liste entière. Au plus cinq :
    # en retard, du jour, puis celles que la personne a mises « à suivre ».
    # Une tâche sans échéance ni priorité n'apparaît jamais ici.
    TACHES_MAX = 5
    MENTIONS_MAX = 3
    EVENEMENTS_MAX = 6
    PROJETS_MAX = 4
    HORIZON = 7.days
    FRAICHEUR_PROJETS = 7.days

    attr_reader :user, :now

    def initialize(user, now: Time.current)
      @user = user
      @now = now
    end

    def hubs
      @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
    end

    def as_json(*)
      {
        date: now.to_date.iso8601,
        hubs: hubs.map { |h| { id: h.id, name: h.name } },
        agir: agir,
        semaine: semaine,
        projets: projets,
        hub: vie_du_hub,
        toi: toi
      }
    end

    # ── 1. Agir ──────────────────────────────────────────────────────────────
    def agir
      tallies = hubs.map { |h| UnreadTally.for(user, h) }
      messages = tallies.sum { |t| t.pings + t.chats }
      directs = tallies.sum(&:pings)
      taches = taches_ouvertes
      du_jour = taches.select { |t| t[:due_on] && t[:due_on] <= today }
      prioritaires = taches_prioritaires.reject { |t| du_jour.any? { |d| d[:id] == t[:id] } }
      montrees = (du_jour + prioritaires).first(TACHES_MAX)
      mentions = mentions_non_lues

      bloc = {
        messages_non_lus: messages,
        messages_directs: directs,
        taches_du_jour: montrees,
        taches_pour_aujourdhui: du_jour.size,
        taches_en_retard: du_jour.count { |t| t[:due_on] < today },
        taches_ouvertes: taches.size,
        autres_taches: (taches.map { _1[:id] } - montrees.map { _1[:id] }).size,
        mentions: mentions,
        mentions_non_lues: mentions_a_lire.count
      }
      vide = messages.zero? && montrees.empty? && mentions.empty? && taches.empty?
      vide ? nil : bloc
    end

    # ── 2. Ta semaine ────────────────────────────────────────────────────────
    def semaine
      debut = now.beginning_of_day
      fin = (now + HORIZON).end_of_day
      # Bornée en SQL : les participations s'accumulent au fil des ans.
      ids = ScheduleEntry.where(id: ScheduleEntryParticipant.where(user: user).select(:schedule_entry_id),
                                starts_at: debut..fin).pluck(:id)
      return nil if ids.empty?

      evenements = hubs.flat_map do |hub|
        Recording.visible_to(user, hub).active
                 .not_in_cancelled_activity
                 .without_series_rules
                 .where(recordable_type: "ScheduleEntry", recordable_id: ids)
                 .preload(:recordable, :bucket)
                 .select { |r| r.recordable.starts_at&.between?(debut, fin) }
                 .map { |r| evenement(r) }
      end
      liste = evenements.uniq { _1[:id] }.sort_by { |e| e[:starts_at] }.first(EVENEMENTS_MAX)
      liste.empty? ? nil : liste
    end

    # ── 3. Tes projets ───────────────────────────────────────────────────────
    def projets
      ids = ProjectMembership.where(user: user).select(:project_id)
      projets = Project.where(id: ids, hub_id: hubs.map(&:id)).active.where(is_template: false).to_a
      return nil if projets.empty?

      depuis = now - FRAICHEUR_PROJETS
      compte = Event.where(bucket_id: projets.map(&:id), created_at: depuis..)
                    .where.not(actor_id: user.id)
                    .group(:bucket_id).count
      dernier = Event.where(bucket_id: compte.keys).where.not(actor_id: user.id)
                     .group(:bucket_id).maximum(:created_at)

      liste = projets.select { |p| compte[p.id].to_i.positive? }
                     .sort_by { |p| -dernier[p.id].to_i }
                     .first(PROJETS_MAX)
                     .map { |p| { id: p.id, name: p.name, hub_id: p.hub_id, evenements: compte[p.id], dernier: dernier[p.id]&.iso8601 } }
      { a_bouge: liste, total: projets.size }
    end

    # ── 4. La vie du hub ─────────────────────────────────────────────────────
    def vie_du_hub
      recording = MySemisto::NouvellesDuMois.pour(user.member)
      return nil unless recording

      {
        recording_id: recording.id,
        titre: recording.title,
        auteur: recording.creator&.full_name,
        publie_le: recording.created_at.iso8601,
        hub_id: recording.bucket&.hub_id
      }
    end

    # ── 5. Toi chez Semisto ──────────────────────────────────────────────────
    def toi
      wallet = SemosAccount.wallet_of(user.member)
      return nil unless wallet

      { semos_cents: wallet.balance_cents }
    end

    private

    def today = now.to_date

    def taches_ouvertes
      @taches_ouvertes ||= hubs.flat_map do |hub|
        MyTasksQuery.new(user, hub).open_recordings.map { |r| tache(r) }
      end.uniq { _1[:id] }.sort_by { |t| [ t[:due_on] || Date.new(9999), t[:id] ] }
    end

    # « À suivre » (Up Next) : l'ordre choisi par la personne, hub par hub,
    # bornée par `UpNextItem.recordings_for` (visibilité, tâches cochées).
    def taches_prioritaires
      hubs.flat_map do |hub|
        UpNextItem.recordings_for(user, hub).map { |r| tache(r).merge(prioritaire: true) }
      end.uniq { _1[:id] }
    end

    # `visible_to` ajoute à chaque hub l'exception du projet builder (ouvert à
    # tout le réseau) : une même ligne peut revenir par plusieurs hubs. On la
    # garde une fois, et son hub est celui de son projet, pas celui de la boucle.
    def tache(r)
      { id: r.id, title: r.title, type: r.recordable_type, due_on: r.recordable.try(:due_on),
        project: r.bucket&.name, project_id: r.bucket_id, hub_id: r.bucket&.hub_id, prioritaire: false }
    end

    def mentions_a_lire
      # `outside_messaging` comme le compteur v1 : une mention dans un salon est
      # déjà comptée dans `chats`, elle ne doit pas l'être deux fois.
      Notification.where(recipient: user, read_at: nil, kind: "mention", hub_id: hubs.map(&:id)).outside_messaging
    end

    def mentions_non_lues
      mentions_a_lire.order(created_at: :desc).limit(MENTIONS_MAX)
                  .preload(:actor, :recording)
                  .map do |n|
        { id: n.id, actor: n.actor&.full_name, recording_id: n.recording_id,
          title: n.recording&.title, created_at: n.created_at.iso8601, hub_id: n.hub_id }
      end
    end

    def evenement(recording)
      e = recording.recordable
      { id: recording.id, title: recording.title, starts_at: e.starts_at.iso8601, ends_at: e.ends_at&.iso8601,
        all_day: e.all_day, cancelled: e.cancelled?, location: e.location.presence, project: recording.bucket&.name,
        project_id: recording.bucket_id, hub_id: recording.bucket&.hub_id }
    end
  end
end
