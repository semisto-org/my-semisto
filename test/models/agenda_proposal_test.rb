require "test_helper"

# ISC-1574→1581, 1583, 1585 — les PROPOSITIONS de points AU MODÈLE : qui dépose,
# qui décide, ce que valider / reporter / supprimer produisent, et les refus
# nommés. Au modèle parce que l'écran, l'API et la console y passent tous.
class AgendaProposalTest < ActiveSupport::TestCase
  setup do
    @orga = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @createur = User.create!(email_address: "createur-prop@example.com", password: "password", full_name: "Camille Créatrice")
    Membership.create!(user: @createur, hub: @hub, role: "member")
    @lecteur = User.create!(email_address: "lecteur-prop@example.com", password: "password", full_name: "Lou Lecteur")
    Membership.create!(user: @lecteur, hub: @hub, role: "member")

    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @createur)
    [ @orga, @participant, @createur, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @createur).root_recording
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry = reunion!("Semisto Day — automne", 3.days.from_now)
    # L'organisateur DÉSIGNÉ n'est pas le créateur de l'événement (#1010).
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @participant.id ])
  end

  teardown { Current.user = nil }

  def reunion!(title, at_time, type: @type, projet: @project, schedule: @schedule, createur: @createur)
    Recording.compose!(bucket: projet, creator: createur, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: at_time, ends_at: at_time + 3.hours, meeting_type: type),
      title: title).recordable
  end

  def proposer!(par: @participant, titre: "Budget pépinière", description: nil, entry: @entry)
    Current.user = par
    entry.agenda_proposals.create!(author: par, title: titre, description: description)
  ensure
    Current.user = nil
  end

  # ── ISC-1575 — qui dépose ──────────────────────────────────────────────────

  test "un participant et un organisateur proposent ; un simple lecteur est refusé au modèle" do
    assert proposer!(par: @participant).persisted?
    assert proposer!(par: @orga, titre: "Tour météo").persisted?

    Current.user = @lecteur
    assert_raises(AgendaProposal::NotProposer) do
      @entry.agenda_proposals.create!(author: @lecteur, title: "Intrusion")
    end
    assert_equal 2, @entry.agenda_proposals.count
  end

  test "le créateur NON désigné n'est plus organisateur dès qu'un organisateur est nommé — il ne propose pas s'il ne participe pas" do
    assert_not @entry.organized_by?(@createur)
    Current.user = @createur
    assert_raises(AgendaProposal::NotProposer) { @entry.agenda_proposals.create!(author: @createur, title: "Hors jeu") }
  end

  test "pas de proposition sur un événement annulé, ni hors mode réunion" do
    @entry.cancel!(@orga)
    Current.user = @participant
    assert_raises(AgendaProposal::EventCancelled) { @entry.agenda_proposals.create!(author: @participant, title: "Trop tard") }

    other = reunion!("Visite de terrain", 5.days.from_now, type: nil)
    other.update!(meeting_mode: false)
    other.designate_participants!([ @participant.id ])
    assert_raises(ScheduleEntry::NotAMeeting) { other.agenda_proposals.create!(author: @participant, title: "Ici ?") }
  end

  test "un titre est requis et le texte est normalisé" do
    Current.user = @participant
    p = @entry.agenda_proposals.new(author: @participant, title: "   ")
    assert_not p.valid?
    assert p.errors[:title].any?

    ok = @entry.agenda_proposals.create!(author: @participant, title: "  Budget   pépinière ", description: "  \n ")
    assert_equal "Budget pépinière", ok.title
    assert_nil ok.description
  end

  # ── ISC-1578 — valider ─────────────────────────────────────────────────────

  test "valider (organisateur désigné ≠ créateur) crée un POINT en fin d'ODJ, porté par l'auteur, et la proposition disparaît" do
    Current.user = @orga
    @entry.agenda_items.create!(kind: "point", title: "Météo", position: 0)
    @entry.agenda_items.create!(kind: "pause", position: 1)
    Current.user = nil
    prop = proposer!(description: "Deux devis à comparer.\nAvant fin octobre.")

    Current.user = @orga
    item = prop.accept!(@orga)

    assert_equal [ "Météo", "Pause", "Budget pépinière" ], @entry.agenda_items.reload.map(&:display_title)
    assert_equal "point", item.kind
    assert_equal @participant.id, item.owner_id
    assert_includes item.description_text, "Deux devis à comparer."
    assert_not AgendaProposal.exists?(prop.id)
  end

  test "un non-organisateur ne valide, ne reporte ni ne supprime la proposition d'un autre" do
    prop = proposer!(par: @orga, titre: "Point de l'orga")
    Current.user = @participant
    assert_raises(AgendaProposal::NotOrganizer) { prop.accept!(@participant) }
    assert_raises(AgendaProposal::NotOrganizer) { prop.postpone!(@participant) }
    assert_raises(AgendaProposal::NotAuthor) { prop.discard!(@participant) }
    assert_raises(AgendaProposal::NotAuthor) { prop.destroy! }
    assert AgendaProposal.exists?(prop.id)
    assert_empty @entry.agenda_items.reload
  end

  test "valider est refusé sur un événement annulé ; reporter et supprimer restent possibles" do
    prop = proposer!
    reunion!("Semisto Day — hiver", 20.days.from_now)
    @entry.cancel!(@orga)
    Current.user = @orga
    assert_raises(AgendaProposal::EventCancelled) { prop.accept!(@orga) }
    assert prop.postpone!(@orga)
  end

  # ── ISC-1579/1580 — reporter ───────────────────────────────────────────────

  test "reporter réattache à la PROCHAINE édition future du même type — pas une passée, pas une annulée, pas une autre lignée" do
    reunion!("Semisto Day — été", 30.days.ago)
    cancelled = reunion!("Semisto Day — novembre annulé", 10.days.from_now)
    cancelled.cancel!(@createur)
    reunion!("Autre réunion", 8.days.from_now, type: @hub.meeting_types.create!(name: "Point Academy"))
    distant = reunion!("Semisto Day — hiver", 40.days.from_now)
    target = reunion!("Semisto Day — décembre", 20.days.from_now)
    prop = proposer!

    Current.user = @orga
    assert_equal target, @entry.postpone_target(@orga)
    assert_equal target, prop.postpone!(@orga)

    prop.reload
    assert_equal target.id, prop.schedule_entry_id
    assert_equal @entry.id, prop.postponed_from_id
    assert prop.postponed_at.present?
    assert_empty @entry.agenda_proposals.reload
    assert_equal [ prop ], target.agenda_proposals.to_a
    assert_empty target.agenda_items, "reportée, elle reste une PROPOSITION là-bas"
    assert_not_equal distant.id, prop.schedule_entry_id
  end

  test "aucune édition future : refus NOMMÉ, avec le nom du type, et la proposition ne bouge pas" do
    reunion!("Semisto Day — été", 30.days.ago)
    prop = proposer!

    Current.user = @orga
    error = assert_raises(AgendaProposal::NoNextMeeting) { prop.postpone!(@orga) }
    assert_match "Aucune prochaine réunion « Semisto Day » n'est planifiée", error.message
    assert_equal @entry.id, prop.reload.schedule_entry_id
  end

  test "sans type de réunion : refus nommé qui le dit" do
    without_type = reunion!("Réunion ponctuelle", 3.days.from_now, type: nil)
    without_type.designate_organizers!([ @orga.id ])
    prop = proposer!(par: @orga, entry: without_type)

    Current.user = @orga
    error = assert_raises(AgendaProposal::NoNextMeeting) { prop.postpone!(@orga) }
    assert_match "n'a pas de type", error.message
  end

  test "isolation : une édition du même nom dans un AUTRE hub n'est jamais une cible" do
    catalunya = hubs(:catalunya)
    Membership.create!(user: @orga, hub: catalunya, role: "member") unless @orga.memberships.exists?(hub: catalunya)
    cat_project = Project.create!(hub: catalunya, name: "Coordinació", kind: "circle", creator: @orga)
    cat_project.project_memberships.create!(user: @orga)
    agenda_cat = cat_project.install_tool!(kind: "schedule", name: "Calendari", creator: @orga).root_recording
    type_cat = catalunya.meeting_types.create!(name: "Semisto Day")
    reunion!("Semisto Day — Catalunya", 10.days.from_now, type: type_cat, projet: cat_project, schedule: agenda_cat, createur: @orga)
    prop = proposer!

    Current.user = @orga
    assert_nil @entry.postpone_target(@orga)
    assert_raises(AgendaProposal::NoNextMeeting) { prop.postpone!(@orga) }
  end

  # ── ISC-1581 — supprimer, retirer ──────────────────────────────────────────

  test "l'organisateur supprime ; l'auteur retire la sienne ; rien n'arrive à l'ODJ" do
    a = proposer!
    b = proposer!(titre: "Deuxième")

    Current.user = @participant
    b.discard!(@participant)
    Current.user = @orga
    a.discard!(@orga)
    assert_empty @entry.agenda_proposals.reload
    assert_empty @entry.agenda_items.reload
  end

  test "hors requête (console, import), les gardes d'acteur s'effacent — pas celle du mode réunion" do
    Current.user = nil
    p = @entry.agenda_proposals.create!(author: @lecteur, title: "Importé")
    assert p.persisted?
    p.destroy!
    @entry.update!(meeting_mode: false)
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.agenda_proposals.create!(author: @lecteur, title: "Non") }
  end

  # ── ISC-1583 — les organisateurs sont prévenus ─────────────────────────────

  test "une proposition prévient les organisateurs désignés (jamais l'auteur) ; sans désigné, le créateur" do
    proposer!
    assert Notification.exists?(recipient: @orga, recording: @entry.recording, kind: "agenda_proposal", actor: @participant)
    assert_not Notification.exists?(recipient: @participant, kind: "agenda_proposal")
    assert_not Notification.exists?(recipient: @createur, kind: "agenda_proposal")

    free = reunion!("Semisto Day — sans orga", 6.days.from_now)
    free.designate_participants!([ @participant.id ])
    proposer!(entry: free)
    assert Notification.exists?(recipient: @createur, recording: free.recording, kind: "agenda_proposal")
  end

  test "détruire l'événement emporte ses propositions, même hors mode réunion et par qui n'organise pas" do
    prop = proposer!
    @entry.update!(meeting_mode: false)
    Current.user = @participant
    @entry.destroy!
    assert_not AgendaProposal.exists?(prop.id)
  end

  # ── Décision Michael 29/09 — l'exception du participant désigné ────────────

  test "un participant désigné qui n'a que la LECTURE du projet propose et retire la sienne — rien d'autre" do
    guest = User.create!(email_address: "invite-lecture@example.com", password: "password", full_name: "Iris Invitée")
    Membership.create!(user: guest, hub: @hub, role: "member")
    assert_not @project.writable_by?(guest), "le banc ne prouve rien si l'invitée peut écrire"
    @entry.designate_participants!([ @participant.id, guest.id ])

    Current.user = guest
    prop = @entry.agenda_proposals.create!(author: guest, title: "Point d'une invitée")
    assert prop.persisted?

    # Étroite : pas au nom d'un autre, pas de modification, pas de report.
    assert_raises(Project::ReadOnlyAccess) { @entry.agenda_proposals.create!(author: @participant, title: "Au nom d'un autre") }
    assert_raises(AgendaProposal::NotOrganizer) { prop.update!(title: "Réécrit") }
    assert_raises(AgendaProposal::NotOrganizer) { prop.postpone!(guest) }
    # Rien d'autre ne s'ouvre dans le projet : l'ordre du jour reste fermé.
    assert_raises(Project::ReadOnlyAccess, AgendaItem::NotOrganizer) { @entry.agenda_items.create!(kind: "point", title: "Intrusion") }

    prop.discard!(guest)
    assert_not AgendaProposal.exists?(prop.id)
  end

  test "un lecteur du projet NON participant reste refusé" do
    passant = User.create!(email_address: "passant-lecture@example.com", password: "password", full_name: "Paul Passant")
    Membership.create!(user: passant, hub: @hub, role: "member")
    Current.user = passant
    assert_not @entry.proposable_by?(passant)
    assert_raises(AgendaProposal::NotProposer) { @entry.agenda_proposals.create!(author: passant, title: "Non") }
  end

  # ── Décision Michael 29/09 — l'auteur apprend le sort de son point ────────

  test "l'auteur est prévenu quand son point est ajouté, reporté (vers la réunion CIBLE) ou supprimé — jamais de son propre geste" do
    target = reunion!("Semisto Day — décembre", 20.days.from_now)
    a = proposer!(titre: "Ajouté")
    b = proposer!(titre: "Reporté")
    c = proposer!(titre: "Supprimé")
    d = proposer!(titre: "Retiré par son auteur")

    Current.user = @orga
    a.accept!(@orga)
    b.postpone!(@orga)
    c.discard!(@orga)
    Current.user = @participant
    d.discard!(@participant)

    received = Notification.where(recipient: @participant).where("kind LIKE ?", "agenda_proposal_%")
    assert_equal %w[agenda_proposal_accepted agenda_proposal_discarded agenda_proposal_postponed], received.pluck(:kind).sort
    assert_equal @entry.recording.id, received.find_by(kind: "agenda_proposal_accepted").recording_id
    assert_equal target.recording.id, received.find_by(kind: "agenda_proposal_postponed").recording_id, "le report nomme la réunion CIBLE"
    assert_equal @entry.recording.id, received.find_by(kind: "agenda_proposal_discarded").recording_id
    assert received.all? { |n| n.actor_id == @orga.id }
    assert_equal "a reporté ton point à", I18n.t("notifications.kinds.agenda_proposal_postponed")
  end

  test "l'organisateur qui décide de SA propre proposition ne se notifie pas" do
    Current.user = @orga
    prop = @entry.agenda_proposals.create!(author: @orga, title: "Le mien")
    prop.accept!(@orga)
    assert_not Notification.exists?(recipient: @orga, kind: "agenda_proposal_accepted")
  end

  # ── Décision Michael 29/09 — les propositions se ferment avec la réunion ────

  test "réunion terminée ou passée : plus de dépôt, même pour un organisateur ; en cours, même en retard : ouvert" do
    Current.user = @orga
    @entry.start_meeting!(@orga)
    @entry.update!(ends_at: 1.minute.ago, starts_at: 2.hours.ago)
    assert @entry.proposable_by?(@participant), "en cours au-delà de l'heure prévue : on y est encore"

    @entry.end_meeting!(@orga)
    assert @entry.proposals_closed?
    assert_not @entry.proposable_by?(@orga)
    assert_raises(AgendaProposal::Closed) { @entry.agenda_proposals.create!(author: @orga, title: "Trop tard") }
    Current.user = nil
    assert_raises(AgendaProposal::Closed) { @entry.agenda_proposals.create!(author: @orga, title: "Même hors requête") }

    past = reunion!("Semisto Day — jamais démarrée", 3.days.ago)
    past.designate_participants!([ @participant.id ])
    assert past.proposals_closed?, "passée sans avoir été démarrée : close aussi"
    Current.user = @participant
    assert_raises(AgendaProposal::Closed) { past.agenda_proposals.create!(author: @participant, title: "Non") }
  end

  test "après la fin, les gestes des organisateurs sur les propositions EXISTANTES restent possibles" do
    target = reunion!("Semisto Day — décembre", 20.days.from_now)
    a = proposer!(titre: "À reporter")
    b = proposer!(titre: "À supprimer")
    c = proposer!(titre: "À ajouter quand même")
    Current.user = @orga
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)

    assert_equal target, a.postpone!(@orga)
    b.discard!(@orga)
    assert c.accept!(@orga).persisted?
    assert_empty @entry.agenda_proposals.reload
  end

  # ── Michael, 2026-12-15 — refus motivé et soutiens (« 👍 ») ────────────────

  test "l'organisateur refuse avec une note : la proposition reste, l'auteur est prévenu" do
    prop = proposer!
    Current.user = @orga
    prop.refuse!(@orga, "  On en a parlé en octobre.  ")

    prop.reload
    assert prop.refused?
    assert_equal @orga, prop.refused_by
    assert_equal "On en a parlé en octobre.", prop.refusal_note
    assert_equal 1, @entry.agenda_proposals.count, "refuser ne supprime pas"
    n = Notification.find_by!(recipient: @participant, kind: "agenda_proposal_refused")
    assert_equal @orga.id, n.actor_id
    assert_equal @entry.recording.id, n.recording_id
  end

  test "seul un organisateur refuse ou touche à la note" do
    prop = proposer!
    Current.user = @participant
    assert_raises(AgendaProposal::NotOrganizer) { prop.refuse!(@participant, "Non") }
    Current.user = @orga
    assert_raises(AgendaProposal::NotRefused) { prop.update_refusal_note!(@orga, "Note") }
    prop.refuse!(@orga)
    Current.user = @participant
    assert_raises(AgendaProposal::NotOrganizer) { prop.update_refusal_note!(@participant, "Note") }
  end

  test "modifier la note prévient à nouveau (une seule notification) ; la supprimer laisse le point refusé" do
    prop = proposer!
    Current.user = @orga
    prop.refuse!(@orga, "Première raison")
    prop.update_refusal_note!(@orga, "Raison précisée")
    assert_equal "Raison précisée", prop.reload.refusal_note
    assert_equal 1, Notification.where(recipient: @participant, kind: "agenda_proposal_refused").count

    prop.update_refusal_note!(@orga, "")
    prop.reload
    assert_nil prop.refusal_note
    assert prop.refused?
  end

  test "un point refusé peut encore être ajouté ou reporté ; le report efface le refus" do
    target = reunion!("Semisto Day — décembre", 20.days.from_now)
    a = proposer!(titre: "Finalement oui")
    b = proposer!(titre: "Plus tard")
    Current.user = @orga
    a.refuse!(@orga, "Pas maintenant")
    b.refuse!(@orga, "Pas maintenant")
    assert a.accept!(@orga).persisted?
    b.postpone!(@orga)
    b.reload
    assert_equal target, b.schedule_entry
    assert_not b.refused?
    assert_nil b.refusal_note
  end

  test "les participants soutiennent un point, jamais l'auteur le sien ; le geste est idempotent" do
    prop = proposer!
    Current.user = @orga
    prop.support!(@orga)
    prop.support!(@orga)
    assert_equal [ @orga ], prop.supporters.reload.to_a

    Current.user = @participant
    assert_raises(AgendaProposal::NotSupporter) { prop.support!(@participant) }
    Current.user = @lecteur
    assert_raises(AgendaProposal::NotSupporter) { prop.support!(@lecteur) }

    Current.user = @orga
    prop.unsupport!(@orga)
    assert_empty prop.supporters.reload
  end

  test "pas de soutien sur une réunion terminée ; les soutiens partent avec la proposition" do
    prop = proposer!
    Current.user = @orga
    prop.support!(@orga)
    prop.discard!(@orga)
    assert_equal 0, AgendaProposalSupport.count

    prop2 = proposer!(titre: "Autre")
    @entry.update_columns(starts_at: 3.days.ago, ends_at: 3.days.ago + 1.hour)
    assert_raises(AgendaProposal::Closed) { prop2.support!(@orga) }
  end
end
