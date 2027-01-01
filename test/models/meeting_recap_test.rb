require "test_helper"

# T6 Réunions (ISC-810/817) — « La dernière fois » AU MODÈLE.
#
# Ce que ce banc prouve, et qui est tout le sujet de la tranche :
#   • l'état d'une action se calcule au modèle — soldée = réglée en séance OU
#     to-do lié TERMINÉ ; un to-do promu jamais coché ne solde RIEN ;
#   • le bilan est AGRÉGÉ PAR PERSONNE (n faites sur n portées), jamais la
#     liste brute des vingt actions (D5, demande explicite de Michael) ;
#   • « la dernière fois » se RACONTE en un ou deux paragraphes (ISC-1090/1091,
#     #1173) : le résumé de Nova quand il est là, un repli déterministe sinon —
#     et jamais un encart vide ;
#   • l'encart n'existe que quand il y a un type ET une édition précédente
#     VISIBLE — les éditions vivant dans des projets différents du hub, un
#     projet fermé ne doit pas fuir par cette porte.
class MeetingRecapTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @maelle = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer,
                               access: "invite_only")
    [ @maelle ].compact.each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @june = edit!("Semisto Day — été", 90.days.ago)
    @september = edit!("Semisto Day — automne", 2.days.from_now)
  end

  def edit!(title, at_time, project: @project, calendar: @schedule, type: @type)
    recording = Recording.compose!(bucket: project, creator: @organizer, parent: calendar,
                                   recordable: ScheduleEntry.new(starts_at: at_time, meeting_type: type),
                                   title: title)
    entry = recording.recordable
    entry.designate_organizers!([ @organizer.id ])
    entry
  end

  def action!(entry, body, owner: nil)
    entry.meeting_actions.create!(body: body, created_by: @organizer, owner: owner)
  end

  # Un VRAI to-do de la spine, comme celui que naît la promotion (T5).
  def promote!(action, completed: false)
    project = Project.create!(hub: @hub, name: "Pépinière #{action.id}", kind: "circle", creator: @organizer)
    todoset = project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
    list = Recording.compose!(bucket: project, creator: @organizer, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    recording = action.promote!(by: @organizer, todolist_recording_id: list.id)
    recording.recordable.complete!(by: @organizer) if completed
    action.reload
  end

  # ── L'état d'une action (ISC-817) ──────────────────────────────────────────

  test "soldée = réglée en séance OU to-do lié terminé ; un to-do promu jamais coché reste ouvert" do
    settled = action!(@june, "Recompter la caisse du bar")
    settled.settle!
    assert settled.settled?, "réglée en séance → soldée"
    assert_equal :done_inline, settled.state

    done = promote!(action!(@june, "Signer le devis d'irrigation"), completed: true)
    assert done.settled?, "to-do terminé → soldée"
    assert_equal :todo_done, done.state

    in_progress = promote!(action!(@june, "Écrire le protocole d'accueil"), completed: false)
    assert in_progress.outstanding?, "un to-do promu mais jamais coché ne solde rien"
    assert_equal :todo_open, in_progress.state

    bare = action!(@june, "Planifier la fête d'inauguration")
    assert bare.outstanding?
    assert_equal :outstanding, bare.state
  end

  test "les scopes settled/outstanding disent la même chose que les prédicats" do
    settled = action!(@june, "Recompter la caisse")
    settled.settle!
    done = promote!(action!(@june, "Signer le devis"), completed: true)
    in_progress = promote!(action!(@june, "Écrire le protocole"), completed: false)
    bare = action!(@june, "Planifier la fête")

    reach = MeetingAction.where(schedule_entry_id: @june.id)
    assert_equal [ settled.id, done.id ].sort, reach.settled.pluck(:id).sort
    assert_equal [ in_progress.id, bare.id ].sort, reach.outstanding.pluck(:id).sort
  end

  # ── Le bilan PAR PERSONNE (D5) ─────────────────────────────────────────────

  test "le bilan agrège par porteur — jamais la liste brute" do
    3.times { |i| action!(@june, "Maëlle #{i}", owner: @maelle) }
    @june.meeting_actions.where(owner: @maelle).first.settle!
    2.times { |i| action!(@june, "Michael #{i}", owner: @organizer) }
    @june.meeting_actions.where(owner: @organizer).each(&:settle!)
    action!(@june, "Personne ne la porte")

    recap = MeetingRecap.for(entry: @september, viewer: @organizer)
    assert_not_nil recap

    my_lle, michael, orphaned = recap.tallies
    # Maëlle d'abord : 2 ouvertes, c'est elle qui appelle un geste.
    assert_equal @maelle, my_lle.owner
    assert_equal [ 3, 1, 2 ], [ my_lle.total, my_lle.settled, my_lle.outstanding ]
    assert_equal 33, my_lle.percent
    assert_not my_lle.complete?

    assert_equal @organizer, michael.owner
    assert_equal [ 2, 2, 0 ], [ michael.total, michael.settled, michael.outstanding ]
    assert_equal 100, michael.percent
    assert michael.complete?

    assert_nil orphaned.owner, "les actions sans porteur comptent, et ferment la marche"
    assert_equal 1, orphaned.total

    assert_equal 6, recap.total
    assert_equal 3, recap.settled_count
    assert_equal 3, recap.outstanding_count
  end

  test "seules les actions ouvertes sont listées en clair" do
    open = action!(@june, "Écrire le protocole d'accueil", owner: @organizer)
    settled = action!(@june, "Recompter la caisse", owner: @organizer)
    settled.settle!

    recap = MeetingRecap.for(entry: @september, viewer: @organizer)
    assert_equal [ open.id ], recap.outstanding_actions.map(&:id)
  end

  # ── L'essentiel du CR (D5) ─────────────────────────────────────────────────

  # ── LE RÉSUMÉ (ISC-1090/1091, #1173) ───────────────────────────────────────
  #
  # Michael, 2026-09-09 : « on avait juste trois bullet points. Moi je préférerais
  # un résumé un peu plus long, en un ou deux paragraphes ». D'où deux sources —
  # le texte de Nova d'abord, un repli déterministe ensuite — et une seule règle
  # de préséance.

  test "ISC-1091 — le résumé écrit par Nova est servi tel quel, en paragraphes" do
    @june.update!(minutes: "<p>Compte rendu</p><ul><li>Le cursus est lancé</li></ul>")
    @june.write_recap_summary!("La réunion a fait le point sur le cursus.\n\nLa pépinière déménage à l'automne.")
    recap = MeetingRecap.for(entry: @september, viewer: @organizer)

    assert_equal [ "La réunion a fait le point sur le cursus.", "La pépinière déménage à l'automne." ],
                 recap.summary_paragraphs
    assert_equal "La réunion a fait le point sur le cursus.\n\nLa pépinière déménage à l'automne.", recap.summary
    assert recap.summary_by_nova?
  end

  test "ISC-1091 — sans résumé stocké, le repli prend les DEUX premiers paragraphes" do
    @june.update!(minutes: "<h2>L'essentiel</h2><p>Le cursus tient sa promesse.</p>" \
                           "<p>Le bar sera recompté.</p><p>Un troisième paragraphe de trop.</p>")
    recap = MeetingRecap.for(entry: @september, viewer: @organizer)

    assert_equal [ "Le cursus tient sa promesse.", "Le bar sera recompté." ], recap.summary_paragraphs
    assert_not recap.summary_by_nova?, "le repli ne se fait pas passer pour du travail de Nova"
  end

  test "ISC-1091 — un compte rendu fait de puces seules dit quand même quelque chose" do
    @june.update!(minutes: "<ul><li>Le cursus est lancé</li><li>La pépinière déménage</li>" \
                           "<li>Décision : trimestriel</li></ul>")
    assert_equal [ "Le cursus est lancé", "La pépinière déménage" ],
                 MeetingRecap.for(entry: @september, viewer: @organizer).summary_paragraphs
  end

  test "ISC-1091 — le repli est borné à 900 caractères, sur une frontière de PHRASE" do
    sentence = "Le cursus tient sa promesse et les inscriptions avancent bien. "
    @june.update!(minutes: "<p>#{sentence * 40}</p>")
    summary = MeetingRecap.for(entry: @september, viewer: @organizer).summary

    assert_operator summary.length, :<=, MeetingRecap::SUMMARY_LENGTH
    assert_match(/\.\z/, summary, "on coupe après un point, jamais au milieu d'un mot")
    assert_not_includes summary.split(/\s+/), "bie", "aucun mot amputé"
  end

  test "ISC-1091 — un compte rendu vide ne rend PAS d'encart vide" do
    @june.update!(minutes: "")
    recap = MeetingRecap.for(entry: @september, viewer: @organizer)

    assert_nil recap.summary
    assert_empty recap.summary_paragraphs
    assert_not recap.minutes?
  end

  test "ISC-1091 — écrire le compte rendu À LA MAIN jette le résumé périmé de Nova" do
    @june.update!(minutes: "<p>Ancien compte rendu.</p>")
    @june.write_recap_summary!("Un résumé qui parle de l'ancien compte rendu.")

    @june.write_minutes_by_hand!(@organizer, "<p>Le nouveau compte rendu, écrit à la main.</p>")

    recap = MeetingRecap.for(entry: @september, viewer: @organizer)
    assert_not recap.summary_by_nova?
    assert_equal [ "Le nouveau compte rendu, écrit à la main." ], recap.summary_paragraphs
  end

  test "ISC-1091 — un résumé VIDE n'écrase pas celui d'une rédaction précédente" do
    @june.update!(minutes: "<p>Compte rendu.</p>")
    @june.write_recap_summary!("Le résumé de la rédaction précédente.")

    assert_not @june.write_recap_summary!("   "), "un résumé vide n'est pas une écriture"
    assert_equal "Le résumé de la rédaction précédente.", @june.reload.recap_summary
  end

  # ── Quand l'encart n'existe pas ────────────────────────────────────────────

  test "pas de type, ou pas d'édition précédente : aucun encart" do
    @september.update!(meeting_type: nil)
    assert_nil MeetingRecap.for(entry: @september, viewer: @organizer)

    @september.update!(meeting_type: @type)
    assert_nil MeetingRecap.for(entry: @june, viewer: @organizer),
               "la première édition n'a pas de « dernière fois »"
  end

  test "une édition précédente dans un projet FERMÉ ne fuit pas par l'encart" do
    closed = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle", creator: @organizer,
                            access: "invite_only")
    closed.project_memberships.create!(user: @organizer)
    calendar = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    secret = edit!("Semisto Day — secret", 10.days.ago, project: closed, calendar: calendar)
    action!(secret, "Ce que le lecteur ne doit pas voir")

    seen_by_organization = MeetingRecap.for(entry: @september, viewer: @organizer)
    assert_equal secret.id, seen_by_organization.previous.id, "l'admin du hub voit tout"

    seen_by_my_lle = MeetingRecap.for(entry: @september, viewer: @maelle)
    assert_equal @june.id, seen_by_my_lle.previous.id,
                 "un lecteur sans accès au projet fermé remonte à l'édition d'avant"
  end
end
