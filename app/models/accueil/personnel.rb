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
# #378 (the « Bénévole actif » mockup) completes the blocks, each from the rule
# of the screen it leads to:
#   · semaine: the events I take part in OR registered to (an active
#     `EventRegistration` under my address), each with its video link
#     (`AgendaPersonnel#lien_visio`: read in the notes only with projecto),
#     its duration and `registered`;
#   · projets: `detail`, what moved in the last 7 days, by others, among the
#     recordings `Recording.visible_to` lets me read: new messages, new open
#     to-dos, documents edited (and by whom). At most two items;
#   · hub: `welcome` (the directory's newcomers, `HubPage.newcomer_members`),
#     `thanks` (the latest mission thank addressed to me, in the window of the
#     member home), `playbook` (a key page I have not read, `PlaybookVue#a_lire`,
#     projecto only);
#   · toi: `next_activity` (my next Academy activity as a participant, the
#     member home's tickets), `marketplace_new` (listings published by others
#     in my hubs in the last 7 days, the whole hub: decision 2026-12-14;
#     ASBL members with projecto only, like `/my/marketplace`);
#   · every member-space block (news, welcome, thanks, playbook, Semos, next
#     activity, marketplace) needs projecto in the hub it comes from, like
#     the screen it borrows from: a token without it never reads them;
#   · feedback: the person who receives feedback (`User.feedback_recipient`),
#     when I may write to them from one of my hubs (the v1 launcher's rule).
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

    WELCOME_MAX = 3
    FRESH_ITEMS = 7.days
    DETAIL_MAX = 2
    DOCUMENT_TYPES = %w[Document Upload CloudLink].freeze

    attr_reader :user, :now

    # `token`: the bearer's token; without it (or without projecto in a hub),
    # nothing that the projecto screens guard is read for that hub.
    def initialize(user, now: Time.current, token: nil, impersonation: false)
      @user = user
      @now = now
      @token = token
      @impersonation = impersonation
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
        toi: toi,
        feedback: feedback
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
      mine = ScheduleEntryParticipant.where(user: user).select(:schedule_entry_id)
      ids = ScheduleEntry.where(starts_at: debut..fin)
                         .where("schedule_entries.id IN (?) OR schedule_entries.id IN (?)", mine, registered_entry_ids)
                         .pluck(:id)
      return nil if ids.empty?

      evenements = hubs.flat_map do |hub|
        Recording.visible_to(user, hub).active
                 .not_in_cancelled_activity
                 .without_series_rules
                 .where(recordable_type: "ScheduleEntry", recordable_id: ids)
                 .preload(:recordable, :bucket)
                 .select { |r| r.recordable.starts_at&.between?(debut, fin) }
                 .map { |r| evenement(r, hub) }
      end
      liste = evenements.uniq { _1[:id] }.sort_by { |e| e[:starts_at] }.first(EVENEMENTS_MAX)
      liste.empty? ? nil : liste
    end

    # ── 3. Tes projets ───────────────────────────────────────────────────────
    def projets
      ids = ProjectMembership.where(user: user).select(:project_id)
      projets = Project.where(id: ids, hub_id: hubs.map(&:id)).active.where(is_template: false).includes(:hub).to_a
      return nil if projets.empty?

      depuis = now - FRAICHEUR_PROJETS
      compte = Event.where(bucket_id: projets.map(&:id), created_at: depuis..)
                    .where.not(actor_id: user.id)
                    .group(:bucket_id).count
      dernier = Event.where(bucket_id: compte.keys).where.not(actor_id: user.id)
                     .group(:bucket_id).maximum(:created_at)

      shown = projets.select { |p| compte[p.id].to_i.positive? }
                     .sort_by { |p| -dernier[p.id].to_i }
                     .first(PROJETS_MAX)
      moves = details(shown, depuis)
      liste = shown.map { |p| { id: p.id, name: p.name, hub_id: p.hub_id, evenements: compte[p.id], dernier: dernier[p.id]&.iso8601, detail: moves[p.id] || [] } }
      { a_bouge: liste, total: projets.size }
    end

    # ── 4. La vie du hub ─────────────────────────────────────────────────────
    def vie_du_hub
      block = { news: news, welcome: welcome, thanks: thanks, playbook: playbook }
      block.values.all?(&:nil?) ? nil : block
    end

    # ── 5. Toi chez Semisto ──────────────────────────────────────────────────
    def toi
      block = { semos_cents: semos_cents, next_activity: next_activity, marketplace_new: marketplace_new }
      block.values.all?(&:nil?) ? nil : block
    end

    # « Une idée pour améliorer My Semisto ? Écris-nous. »: a direct message to
    # the feedback recipient, from the first of my hubs where I may write to them.
    def feedback
      recipient = User.feedback_recipient
      return nil if recipient.nil? || recipient.id == user.id

      hub = hubs.find { |h| User.pingable_by(user, h).exists?(recipient.id) }
      hub && { user_id: recipient.id, hub_id: hub.id }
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
    def tache(r) = MesTaches.ligne(r)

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

    def member = @member ||= user.member

    # Every member-space block borrows the gate of its source screen: projecto
    # in the hub the line comes from. Memoized per hub (one grant read each).
    def projecto?(hub_or_id)
      id = hub_or_id.is_a?(Hub) ? hub_or_id.id : hub_or_id
      @projecto ||= {}
      return @projecto[id] if @projecto.key?(id)

      hub = hubs.find { _1.id == id }
      @projecto[id] = hub.present? && @token.present? && @token.scope?(:projecto, hub)
    end

    # The forms of the events I registered to under my own address.
    def registered_entry_ids
      @registered_entry_ids ||= EventRegistrationForm
                                .where(id: EventRegistration.active.where(email: user.email_address.to_s.downcase).select(:event_registration_form_id))
                                .pluck(:schedule_entry_id)
    end

    def evenement(recording, hub)
      e = recording.recordable
      minutes = ((e.ends_at - e.starts_at) / 60).round if e.ends_at && !e.all_day
      { id: recording.id, title: recording.title, starts_at: e.starts_at.iso8601, ends_at: e.ends_at&.iso8601,
        all_day: e.all_day, cancelled: e.cancelled?, location: e.location.presence, project: recording.bucket&.name,
        project_id: recording.bucket_id, hub_id: recording.bucket&.hub_id,
        video_url: video_link(hub).lien_visio(e), duration_minutes: minutes&.positive? ? minutes : nil,
        registered: registered_entry_ids.include?(e.id) }
    end

    # The agenda's rule for the video link, per hub (notes only with projecto).
    def video_link(hub)
      @video_link ||= {}
      @video_link[hub.id] ||= AgendaPersonnel.new(user, debut: today, fin: today, visio_notes: projecto?(hub))
    end

    # What moved in these projects since `since`, by others, among what I can
    # read: { project_id => [{ kind: messages|todos|documents, count, by }] },
    # at most two items each. Grouped queries per hub, never per project.
    def details(projects, since)
      counts = Hash.new { |h, k| h[k] = {} }
      last_editor = {}
      projects.group_by(&:hub).each do |hub, in_hub|
        readable = Recording.visible_to(user, hub).active.where(bucket_id: in_hub.map(&:id))
        fresh = readable.where(created_at: since..).where.not(creator_id: user.id)
        fresh.where(recordable_type: "Message").group(:bucket_id).count.each { |id, n| counts[id][:messages] = n }
        fresh.where(recordable_type: "Todo").joins("INNER JOIN todos ON todos.id = recordings.recordable_id")
             .where(todos: { completed: false }).group(:bucket_id).count.each { |id, n| counts[id][:todos] = n }
        edits = Event.where(bucket_id: in_hub.map(&:id), target_type: "Recording", action: %w[created updated], created_at: since..)
                     .where(target_id: readable.where(recordable_type: DOCUMENT_TYPES).select(:id))
                     .where.not(actor_id: user.id)
        edits.group(:bucket_id).distinct.count(:target_id).each { |id, n| counts[id][:documents] = n }
        last_editor.merge!(edits.order(Arel.sql("events.bucket_id, events.created_at DESC, events.id DESC"))
                                .pluck(Arel.sql("DISTINCT ON (events.bucket_id) events.bucket_id"), :actor_id).to_h)
      end
      names = User.where(id: last_editor.values.uniq).to_h { |u| [ u.id, u.display_name ] }
      counts.to_h do |id, c|
        items = []
        items << { kind: "messages", count: c[:messages] } if c[:messages]
        items << { kind: "todos", count: c[:todos] } if c[:todos]
        items << { kind: "documents", count: c[:documents], by: names[last_editor[id]] } if c[:documents]
        [ id, items.first(DETAIL_MAX) ]
      end
    end

    # The latest « Nouvelles du mois » I may read (`GET /my/news/:id`, projecto).
    def news
      recording = member && MySemisto::NouvellesDuMois.pour(member)
      return nil unless recording && projecto?(recording.bucket&.hub_id)

      { recording_id: recording.id, titre: recording.title, auteur: recording.creator&.full_name,
        publie_le: recording.created_at.iso8601, hub_id: recording.bucket&.hub_id }
    end

    # « Bienvenue à »: at most three newcomers of my hubs, as the directory
    # shows them (`/my/directory`, projecto).
    def welcome
      people = hubs.select { projecto?(_1) }.flat_map do |hub|
        HubPage.newcomer_members(user, hub, impersonation: @impersonation, today: today, limit: WELCOME_MAX)
               .map { |m| { id: m.id, name: m.name, first_name: m.first_name.presence || m.name, hub_id: hub.id } }
      end.uniq { _1[:id] }.first(WELCOME_MAX)
      people.presence
    end

    # « Un merci pour toi »: the latest thank with a note addressed to me, for a
    # mission of one of my hubs, in the member home's window (`/my/member_home`, projecto).
    def thanks
      return nil unless member

      thank = MissionThank.joins(:mission)
                          .where(to_member_id: member.id, missions: { hub_id: hubs.select { projecto?(_1) }.map(&:id) })
                          .where(created_at: MySemisto::Home::THANKS_WINDOW.ago(now)..)
                          .where.not(note: [ nil, "" ])
                          .includes(:from_member, :mission)
                          .order(created_at: :desc, id: :desc).first
      return nil unless thank

      { note: thank.note, from: thank.from_member&.first_name.presence || thank.from_member&.name,
        mission_id: thank.mission_id, at: thank.created_at.iso8601, hub_id: thank.mission.hub_id }
    end

    # « Playbook · à lire »: the most recently updated key page I have not read.
    def playbook
      pages = hubs.select { projecto?(_1) }.flat_map do |hub|
        view = PlaybookVue.new(user, hub)
        view.lecteur? ? view.a_lire.map { |r| [ r, hub ] } : []
      end
      recording, hub = pages.max_by { |r, _| [ r.updated_at, r.id ] }
      recording && { recording_id: recording.id, title: recording.title, hub_id: hub.id }
    end

    # « Prochaine activité »: my next Academy activity as a participant, in my
    # hubs (`/my/activities`, projecto).
    def next_activity
      return nil unless member

      activities = MySemisto::AccessibleActivities.for(member).participations.select { |a| projecto?(a.hub_id) }
      ticket = MySemisto::Home.new(member, activities: activities, today: today, now: now).tickets.first
      return nil unless ticket

      day = (ticket.starts_at || ticket.activity.academy_first_day)&.to_date
      { id: ticket.activity.id, name: ticket.activity.name, day: day&.iso8601 }
    end

    # « Mes Semos »: my wallet's balance, when it lives in one of my hubs and
    # the token carries projecto there (stricter than `/my/semos`, which reads
    # the token's hub only: the home merges every hub).
    def semos_cents
      wallet = member && SemosAccount.wallet_of(member)
      wallet && projecto?(wallet.hub_id) ? wallet.balance_cents : nil
    end

    # « Marketplace »: listings others published in my hubs in the last 7 days.
    def marketplace_new
      return nil unless member&.asbl_member?

      hub_ids = MarketplaceListing.hubs_for(member).where(id: hubs.select { projecto?(_1) }.map(&:id)).pluck(:id)
      return nil if hub_ids.empty?

      count = MarketplaceListing.published.where(hub_id: hub_ids, published_at: (now - FRESH_ITEMS)..)
                                .where.not(member_id: member.id).count
      count.positive? ? count : nil
    end
  end
end
