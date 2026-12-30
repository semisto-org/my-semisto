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
#     projecto only), `upcoming` (what is coming at my hubs, `HubPage` /
#     `AgendaPersonnel#upcoming_for`, with hub_id), `admins` (admins of each of
#     my hubs with projecto, to write to them — replaces the per-hub page);
#   · toi: `semos` (wallet states of AccueilMembre: activate | wallet, projecto
#     in the wallet's hub or the hub where Semos are open), `notebooks` (two
#     latest Carnets I can read, ASBL members with projecto in any hub, like
#     AccueilMembre), `next_activity` (my next Academy activity as a participant,
#     the member home's tickets), `marketplace_new` (listings published by others
#     in my hubs in the last 7 days, the whole hub: decision 2026-12-14;
#     ASBL members with projecto only, like `/my/marketplace`),
#     `herbarium` ({lived}, projecto in any of my hubs, when I have stamps);
#   · `invitation_annuaire` (root): directory invite banner, same rule as
#     `/my/member_home` (never while impersonating);
#   · every member-space block (news, welcome, thanks, playbook, upcoming,
#     admins, Semos, notebooks, next activity, marketplace, herbarium) needs
#     projecto in the hub it comes from, like the screen it borrows from: a
#     token without it never reads them;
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
    include MySemistoHelper

    # Maquette validée le 2026-11-30 : jamais la liste entière. Au plus cinq :
    # en retard, du jour, puis celles que la personne a mises « à suivre ».
    # Une tâche sans échéance ni priorité n'apparaît jamais ici.
    TACHES_MAX = 5
    MENTIONS_MAX = 3
    # « On t'attend » (2026-12-30): what someone asks of me and I have not opened.
    WAITING_KINDS = %w[mention assignment mail_review].freeze
    WAITING_MAX = 3
    WAITING_READ = 40
    # An assignment is also in « Mes tâches »: past this, it is no news.
    ASSIGNMENT_FRESHNESS = 14.days
    PEOPLE_MAX = 3
    EVENEMENTS_MAX = 6
    PROJETS_MAX = 4
    HORIZON = 7.days
    FRAICHEUR_PROJETS = 7.days

    WELCOME_MAX = 3
    UPCOMING_MAX = 6
    FRESH_ITEMS = 7.days
    DETAIL_MAX = 2
    DOCUMENT_TYPES = %w[Document Upload CloudLink].freeze

    attr_reader :user, :member, :now

    # `actor`: a team `User` or a portal `Member` (never elevated to User).
    # `token`: the bearer's token; without it (or without projecto in a hub),
    # nothing that the projecto screens guard is read for that hub. A portal
    # session (`MemberApiToken`) reads member-space blocks for its enrollments.
    def initialize(actor, now: Time.current, token: nil, impersonation: false)
      @user = MemberActor.user_of(actor)
      @member = MemberActor.of(actor)
      @now = now
      @token = token
      @impersonation = impersonation
    end

    # Team session: User present. Portal: Member only (user is nil).
    def team_session? = user.present?

    def hubs
      @hubs ||= if user
        user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
      elsif member
        Hub.where(id: member.member_enrollments.where(left_on: nil).select(:hub_id)).order(:id).to_a
      else
        []
      end
    end

    def as_json(*)
      {
        date: now.to_date.iso8601,
        hubs: hubs.map { |h| { id: h.id, name: h.name } },
        invitation_annuaire: invitation_annuaire,
        vers_designs: vers_designs,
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
      return nil unless team_session?

      tallies = hubs.map { |h| UnreadTally.for(user, h) }
      messages = tallies.sum { |t| t.pings + t.chats }
      directs = tallies.sum(&:pings)
      taches = taches_ouvertes
      du_jour = taches.select { |t| t[:due_on] && t[:due_on] <= today }
      prioritaires = taches_prioritaires.reject { |t| du_jour.any? { |d| d[:id] == t[:id] } }
      montrees = (du_jour + prioritaires).first(TACHES_MAX)
      mentions = mentions_non_lues
      waiting = waiting_on_me(shown: montrees.map { _1[:id] })

      bloc = {
        messages_non_lus: messages,
        messages_directs: directs,
        taches_du_jour: montrees,
        taches_pour_aujourdhui: du_jour.size,
        taches_en_retard: du_jour.count { |t| t[:due_on] < today },
        taches_ouvertes: taches.size,
        autres_taches: (taches.map { _1[:id] } - montrees.map { _1[:id] }).size,
        mentions: mentions,
        mentions_non_lues: mentions_a_lire.count,
        waiting: waiting.first(WAITING_MAX),
        waiting_others: [ waiting.size - WAITING_MAX, 0 ].max
      }
      vide = messages.zero? && montrees.empty? && mentions.empty? && waiting.empty? && taches.empty?
      vide ? nil : bloc
    end

    # ── 2. Ta semaine ────────────────────────────────────────────────────────
    def semaine
      return nil unless team_session?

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
                 .preload(:bucket, recordable: %i[agenda_items organizers participants])
                 .select { |r| r.recordable.starts_at&.between?(debut, fin) }
                 .map { |r| evenement(r, hub) }
      end
      liste = evenements.uniq { _1[:id] }.sort_by { |e| e[:starts_at] }.first(EVENEMENTS_MAX)
      liste.empty? ? nil : liste
    end

    # ── 3. Tes projets ───────────────────────────────────────────────────────
    def projets
      return nil unless team_session?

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
    # Also carries what the per-hub page (#376) used to: upcoming events and
    # admins, so `/` is the only door (no more `/hubs/:id`).
    def vie_du_hub
      bloc_si_contenu(news: news, welcome: welcome, thanks: thanks, playbook: playbook, upcoming: upcoming, admins: admins)
    end

    # ── 5. Toi chez Semisto ──────────────────────────────────────────────────
    def toi
      bloc_si_contenu(semos: semos, notebooks: notebooks, next_activity: next_activity, marketplace_new: marketplace_new, herbarium: herbarium)
    end

    # Directory invite banner (member home's rule): never while impersonating.
    def invitation_annuaire
      return nil if @impersonation || member.nil?

      member.directory_invite? || nil
    end

    # Garden holder who is not an association member → /my/designs (AccueilMembre).
    def vers_designs
      return nil if @impersonation || member.nil?

      (!member.asbl_member? && member.design_holder?) || nil
    end

    # « Une idée pour améliorer My Semisto ? Écris-nous. »: a direct message to
    # the feedback recipient, from the first of my hubs where I may write to them.
    def feedback
      return nil unless team_session?

      recipient = User.feedback_recipient
      return nil if recipient.nil? || recipient.id == user.id

      hub = hubs.find { |h| User.pingable_by(user, h).exists?(recipient.id) }
      hub && { user_id: recipient.id, hub_id: hub.id }
    end

    private

    def today = now.to_date

    def bloc_si_contenu(attrs)
      attrs.values.all?(&:nil?) ? nil : attrs
    end

    # User for team sessions; Member for the portal (Annuaire, etc.).
    def directory_actor = user || member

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
                  .with_mail_of(user, mail: @token.respond_to?(:carries?) && @token.carries?(:mail))
    end

    # Unread notifications where a person asks something of me: a mention, a
    # task, an event or an email entrusted, an email to proofread. Never twice
    # the same thing, never a task already shown today, done or trashed.
    def waiting_on_me(shown:)
      notifications = Notification.where(recipient: user, read_at: nil, kind: WAITING_KINDS, hub_id: hubs.map(&:id)).outside_messaging
                                  .with_mail_of(user, mail: @token.respond_to?(:carries?) && @token.carries?(:mail))
                                  .where.not(actor_id: [ nil, user.id ])
                                  .where("notifications.kind <> 'assignment' OR notifications.created_at >= ?", now - ASSIGNMENT_FRESHNESS)
                                  .order(created_at: :desc, id: :desc).limit(WAITING_READ)
                                  .preload(:actor, :mail_conversation, :mail_review, recording: :recordable)
      notifications.select { |n| still_waiting?(n, shown) }
                   .uniq { |n| [ n.recording_id, n.mail_conversation_id, n.mail_review_id ] }
                   .map do |n|
        { id: n.id, kind: waiting_kind(n), actor: n.actor.full_name, actor_short: n.actor.display_name,
          title: n.title, created_at: n.created_at.iso8601, hub_id: n.hub_id }
      end
    end

    def still_waiting?(notification, shown)
      recording = notification.recording
      return notification.email? if recording.nil?
      return false unless recording.status == "active"
      return true unless notification.kind == "assignment"

      target = recording.recordable
      return false if shown.include?(recording.id) || target.try(:completed)
      return true unless target.is_a?(ScheduleEntry)

      !target.cancelled? && (target.ends_at || target.starts_at) >= now
    end

    # What an « assignment » entrusts: a task, an event or an email.
    def waiting_kind(notification)
      return notification.kind unless notification.kind == "assignment"
      return "email" if notification.email?

      notification.recording&.recordable_type == "ScheduleEntry" ? "event" : "task"
    end

    def mentions_non_lues
      mentions_a_lire.order(created_at: :desc).limit(MENTIONS_MAX)
                  .preload(:actor, :recording, :mail_conversation, :mail_review)
                  .map do |n|
        { id: n.id, actor: n.actor&.full_name, recording_id: n.recording_id,
          mail_conversation_id: n.mail_conversation_id, mail_review_id: n.mail_review_id, title: n.title, created_at: n.created_at.iso8601, hub_id: n.hub_id }
      end
    end

    # Every member-space block borrows the gate of its source screen: projecto
    # in the hub the line comes from. Memoized per hub (one grant read each).
    # Portal sessions (`MemberApiToken`) open these blocks for enrollment hubs
    # (same rule as `require_scope!(:projecto)` on member controllers).
    def projecto?(hub_or_id)
      id = hub_or_id.is_a?(Hub) ? hub_or_id.id : hub_or_id
      @projecto ||= {}
      return @projecto[id] if @projecto.key?(id)

      hub = hubs.find { _1.id == id }
      @projecto[id] = if hub.nil? || @token.nil?
        false
      elsif @token.is_a?(MemberApiToken)
        true
      else
        @token.scope?(:projecto, hub)
      end
    end

    def hubs_projecto
      @hubs_projecto ||= hubs.select { projecto?(_1) }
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
        registered: registered_entry_ids.include?(e.id), ended: e.meeting_ended?, has_agenda: e.agenda_items.any? }
        .merge(event_people(e))
    end

    # Who else is there, organizers first: a few first names, and how many more.
    def event_people(entry)
      others = (entry.organizers.to_a | entry.participants.to_a).reject { _1.id == user.id }
      { people: others.first(PEOPLE_MAX).map(&:display_name), people_others: [ others.size - PEOPLE_MAX, 0 ].max }
    end

    # The agenda's rule for the video link, per hub (notes only with projecto).
    def video_link(hub)
      @video_link ||= {}
      @video_link[hub.id] ||= AgendaPersonnel.new(user, debut: today, fin: today, visio_notes: projecto?(hub))
    end

    # Shared « upcoming » reader (same window as HubPage#upcoming).
    def agenda_hub
      @agenda_hub ||= AgendaPersonnel.new(user, debut: today, fin: today)
    end

    def hub_admin_row(hub)
      people = hub_admins(hub)
      people.presence && { hub_id: hub.id, name: hub.name, people: people }
    end

    def hub_admins(hub)
      User.where(id: hub.memberships.where(role: "admin").select(:user_id), kind: "human").par_nom.map do |u|
        me = user ? u.id == user.id : u.id == member&.user&.id
        { id: u.id, name: u.display_name, me: me }
      end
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

    # « Nouveaux membres »: at most three newcomers of my hubs, same shape as
    # the former hub page (name, role, commune, Annuaire door).
    def welcome
      return nil unless directory_actor

      people = hubs_projecto.flat_map do |hub|
        HubPage.newcomer_members(directory_actor, hub, impersonation: @impersonation, today: today, limit: WELCOME_MAX)
               .map { |m| { id: m.id, name: m.name, role: I18n.t("hub_page.newcomer_role"), commune: my_semisto_commune(m.city), hub_id: hub.id } }
      end.uniq { _1[:id] }.first(WELCOME_MAX)
      people.presence
    end

    # « Un merci pour toi »: the latest thank with a note addressed to me, for a
    # mission of one of my hubs, in the member home's window (`/my/member_home`, projecto).
    def thanks
      return nil unless member

      thank = MissionThank.joins(:mission)
                          .where(to_member_id: member.id, missions: { hub_id: hubs_projecto.map(&:id) })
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
      return nil unless team_session?

      pages = hubs_projecto.flat_map do |hub|
        view = PlaybookVue.new(user, hub)
        view.lecteur? ? view.a_lire.map { |r| [ r, hub ] } : []
      end
      recording, hub = pages.max_by { |r, _| [ r.updated_at, r.id ] }
      recording && { recording_id: recording.id, title: recording.title, hub_id: hub.id }
    end

    # « Bientôt au hub »: next events of my hubs (HubPage / Agenda), soonest first.
    def upcoming
      return nil unless team_session?

      events = hubs_projecto.flat_map do |hub|
        agenda_hub.upcoming_for(hub, HubPage::UPCOMING).map do |e|
          e.slice(:id, :title, :starts_at, :all_day, :pole, :openable, :website_url).merge(hub_id: hub.id)
        end
      end
      events.sort_by { |e| [ e[:starts_at].to_s, e[:id] ] }.first(UPCOMING_MAX).presence
    end

    # Admins of each of my hubs (HubPage), to write to them from the home.
    def admins
      hubs_projecto.filter_map { |hub| hub_admin_row(hub) }.presence
    end

    # « Prochaine activité »: my next Academy activity as a participant, in my
    # hubs (`/my/activities`, projecto).
    def next_activity
      return nil unless member

      activities = MySemisto::AccessibleActivities.for(member).participations.select { |a| projecto?(a.hub_id) }
      ticket = MySemisto::Home.new(member, activities: activities, today: today, now: now).tickets.first
      return nil unless ticket

      day = ticket.starts_at ? ticket.starts_at.in_time_zone.to_date : ticket.activity.academy_first_day&.to_date
      { id: ticket.activity.id, name: ticket.activity.name, day: day&.iso8601 }
    end

    # « Mes Semos », same three states as AccueilMembre (nil / activate / wallet),
    # gated by projecto in the hub where the wallet lives or where Semos are open.
    def semos
      return nil unless member

      wallet = SemosAccount.wallet_of(member)
      return activate_semos unless wallet
      return nil unless projecto?(wallet.hub_id)

      month = today.all_month
      gains = Semos::Wallet.statement(wallet).select { _1.amount_cents.positive? && month.cover?(_1.entry.occurred_on) }
      latest = gains.first
      {
        state: "wallet",
        balance_cents: wallet.balance_cents,
        month_gain_cents: gains.sum(&:amount_cents),
        month_gain_reason: latest && [ latest.label, latest.detail.presence ].compact.join(" · ")
      }
    end

    def activate_semos
      hub = Semos::Wallet.hub_for(member, on: today)
      hub && projecto?(hub) ? { state: "activate" } : nil
    end

    # « Nouveaux Carnets »: two latest, association members only (Carnets screen),
    # when I have projecto in at least one hub. Nil when the list is empty.
    def notebooks
      return nil unless member && hubs_projecto.any? && (@impersonation || member.asbl_member?)

      Carnet.visible_to(member).recent_first.includes(:authors).with_attached_pdf.limit(AccueilMembre::NOTEBOOKS).map { |carnet|
        {
          id: carnet.id,
          title: carnet.title,
          authors: carnet.authors.any? ? I18n.t("carnets.by", names: carnet.author_names.to_sentence) : nil,
          cover: carnet.cover_available? ? "/my/notebooks/#{carnet.id}/cover" : nil,
          url: "/app/member/notebooks/#{carnet.id}"
        }
      }.presence
    end

    # « Marketplace »: listings others published in my hubs in the last 7 days.
    def marketplace_new
      return nil unless member&.asbl_member?

      hub_ids = MarketplaceListing.hubs_for(member).where(id: hubs_projecto.map(&:id)).pluck(:id)
      return nil if hub_ids.empty?

      count = MarketplaceListing.published.where(hub_id: hub_ids, published_at: (now - FRESH_ITEMS)..)
                                .where.not(member_id: member.id).count
      count.positive? ? count : nil
    end

    # « Mon herbier » teaser: lived activities with stamps, when I have projecto
    # in at least one hub (member space gate). Full strip stays on /member/herbarium.
    def herbarium
      return nil unless member && hubs_projecto.any?

      lived = MySemisto::Herbarium.new(member, today: today).collected.size
      lived.positive? ? { lived: lived } : nil
    end
  end
end
