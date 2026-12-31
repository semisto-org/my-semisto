require "test_helper"

# Le fil se lit PAR SUJET (parité Basecamp 5 — « Completely revamped activity
# view »). Trois commentaires sur le même message faisaient trois lignes
# identiques à l'œil : le fil radotait alors qu'il s'était passé UNE chose. Les
# événements consécutifs d'une même journée qui portent sur le même recording se
# replient donc en un bloc.
#
# #1030 — cette règle se prouvait à travers la FRISE de l'écran « Toute
# l'activité », qui n'existe plus : le résumé y est désormais la seule lecture.
# La règle, elle, sert toujours — « Mon activité » la rend. On la prouve donc là
# où elle vit, dans le MOTEUR (`ActivityDays`), plutôt que de la rattacher à
# l'écran suivant qui l'affichera ; le RENDU du repli reste couvert par
# `my_activity_test` (fournées, blocs, éléments listés).
class ActivityDaysFoldingTest < ActiveSupport::TestCase
  # Le moteur, nu. `ActivityDays` est un concern de contrôleur dont les méthodes
  # sont privées : on les ouvre ici, et rien d'autre — pas de session, pas de
  # requête, pas de vue. `starred_project_ids` retombe sur une liste vide sans
  # `Current.user`, ce qui est exactement le cas hors requête (le résumé
  # quotidien tourne comme ça, dans un job).
  class Engine
    include ActivityDays
    public :build_days, :group_by_subject, :wrap_up
  end

  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @engine = Engine.new
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # Le cas nominal de leur annonce : « 3 comments » en UN bloc, pas trois lignes.
  # Et le repli ne mange pas les sujets voisins.
  test "trois commentaires consécutifs sur le même sujet se replient en un bloc" do
    weather = topic("Point météo", il_y_a: 40.minutes)
    topic("Sujet B", il_y_a: 30.minutes)
    3.times { |i| comment(weather, @user, il_y_a: (10 - i).minutes) }

    blocks = @engine.group_by_subject(thread)

    # Trois commentaires + la création de « Point météo » ne se rejoignent pas :
    # « Sujet B » s'intercale entre eux, et le fil reste chronologique.
    assert_equal [ 3, 1, 1 ], blocks.map(&:size)
    assert_equal %w[commented commented commented], blocks.first.map(&:action)
    assert_equal "Point météo", blocks.first.first.target.title
  end

  # CONSÉCUTIFS seulement : si un autre sujet s'intercale, on ne téléporte pas un
  # événement à travers la journée pour le coller à son jumeau.
  test "un sujet coupé par un autre ne se replie pas" do
    weather = topic("Point météo", il_y_a: 40.minutes)
    comment(weather, @user, il_y_a: 30.minutes)
    topic("Sujet B", il_y_a: 20.minutes)
    comment(weather, @user, il_y_a: 10.minutes)

    blocks = @engine.group_by_subject(thread)

    # Du plus récent au plus ancien : le commentaire d'après la coupure reste
    # seul, « Sujet B » aussi, et le premier commentaire se replie avec la
    # création qu'il suit — ils portent sur le même sujet et se suivent.
    assert_equal [ 1, 1, 2 ], blocks.map(&:size)
  end

  # Deux personnes sur le même sujet font UN bloc : le repli porte sur le sujet,
  # pas sur l'auteur — c'est la phrase du bloc qui nomme les acteurs.
  test "des acteurs différents sur le même sujet ne cassent pas le bloc" do
    weather = topic("Point météo", il_y_a: 40.minutes)
    comment(weather, @other_one, il_y_a: 20.minutes)
    comment(weather, @user, il_y_a: 10.minutes)

    blocks = @engine.group_by_subject(thread)

    assert_equal [ 3 ], blocks.map(&:size)
    assert_equal [ @user.id, @other_one.id, @user.id ], blocks.first.map(&:actor_id)
  end

  # La clé du repli est la paire (target_type, target_id) portée par l'Event
  # lui-même : elle survit à la disparition de la cible. Deux sujets EFFACÉS ne
  # se confondent donc pas en un seul bloc — ce que grouper par `target` (nil de
  # part et d'autre) aurait fait.
  test "deux sujets effacés restent deux sujets" do
    one = topic("Point météo", il_y_a: 40.minutes)
    two = topic("Sujet B", il_y_a: 30.minutes)
    Recording.where(id: [ one.id, two.id ]).delete_all

    blocks = @engine.group_by_subject(thread)

    assert_equal [ 1, 1 ], blocks.map(&:size)
    assert_nil blocks.first.first.target, "la cible a bien disparu — c'est le cas qu'on éprouve"
  end

  # Les journées, elles, restent découpées par date — le repli vit DANS une
  # journée, il ne traverse pas minuit.
  test "le repli ne traverse pas une frontière de journée" do
    weather = topic("Point météo", il_y_a: 40.minutes)
    eve = comment(weather, @user, at_time: 1.day.ago.middle_of_day)

    days = @engine.build_days(thread)

    assert_equal 2, days.size
    assert_equal [ 1, 1 ], days.map { |j| j[:subjects].count },
      "un sujet par journée : le même recording, deux jours, deux blocs"
    assert_equal eve.created_at.to_date, days.last[:date]
  end

  # ── ISC-940 — UN PLAN ÉDITÉ FAIT UNE LIGNE ──────────────────────────────────
  #
  # Un plan qu'on édite est UN geste ; quinze marqueurs posés n'en sont pas
  # quinze. Le repli par sujet ne les rassemblait pas — ce sont quinze recordings
  # DIFFÉRENTS — et le résumé de la journée les alignait un par un.

  test "quinze objets posés sur un plan le même jour font UNE ligne, qui mène au plan" do
    plan = project_plan
    15.times { |i| plan_object(plan, i) }

    block = digest(fold_ancestors: true)

    assert_equal 1, block[:folds].size, "quinze marqueurs, une ligne"
    assert_equal plan.id, block[:folds].first[:recording].id, "la ligne porte le plan — c'est vers lui qu'elle mène"
    assert_equal :plan, block[:folds].first[:kind]
    assert_equal 15, block[:folds].first[:events].size
    assert_empty block[:targets], "aucun marqueur ne garde une ligne à lui"
  end

  # Un jour où UN SEUL objet a bougé donne la même ligne — pas une exception
  # au-delà d'un seuil : « le plan a été mis à jour » est vrai des deux côtés.
  test "un seul objet touché donne exactement la même ligne" do
    plan = project_plan
    plan_object(plan, 0)

    block = digest(fold_ancestors: true)

    assert_equal 1, block[:folds].size
    assert_equal :plan, block[:folds].first[:kind]
    assert_equal 1, block[:folds].first[:events].size
    assert_empty block[:targets]
  end

  # La remontée se fait EN BASE, sur le lien `parent_id`, et traverse les étages :
  # un marqueur vit sous un patch, qui vit sous le plan. Ramené en Ruby objet par
  # objet, ce cas coûterait deux requêtes PAR marqueur.
  test "un objet à deux étages sous le plan se replie quand même dans le plan" do
    plan = project_plan
    patch = Recording.compose!(bucket: @project, creator: @user, parent: plan,
                               recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]),
                               title: "Verger")
    timestamped(patch.record_event!(actor: @user, action: "created"), Time.current.middle_of_day - 30.minutes)
    plan_object(patch, 0)

    block = digest(fold_ancestors: true)

    assert_equal 1, block[:folds].size
    assert_equal plan.id, block[:folds].first[:recording].id
    assert_equal 2, block[:folds].first[:events].size, "le patch ET le marqueur qu'il porte"
  end

  # La ligne dit QUI a édité — les acteurs agrégés, comme partout ailleurs dans
  # le fil. Un plan édité à quatre mains reste une ligne, à deux noms.
  test "la ligne du plan porte tous ses acteurs" do
    plan = project_plan
    plan_object(plan, 0, actor: @user)
    plan_object(plan, 1, actor: @other_one)

    fallback = digest(fold_ancestors: true)[:folds].first

    assert_equal [ @user.id, @other_one.id ].sort, fallback[:events].map(&:actor_id).uniq.sort
  end

  # Deux plans du même projet le même jour ne se confondent pas : le repli est
  # PAR PLAN, pas par projet.
  test "deux plans distincts font deux lignes" do
    one = project_plan(title: "Plan sud")
    two = project_plan(title: "Plan nord")
    plan_object(one, 0)
    plan_object(two, 1)

    folds = digest(fold_ancestors: true)[:folds]

    assert_equal 2, folds.size
    assert_equal [ "Plan nord", "Plan sud" ], folds.map { |f| f[:recording].title }
  end

  # ── ISC-941 — LE HILL CHART ────────────────────────────────────────────────

  test "trois actualisations du même hill chart font UNE ligne, qui mène au to-dos" do
    todoset = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    3.times { |i| hill_snapshot(todoset, i) }

    block = digest(fold_ancestors: true)

    fallbacks = block[:folds].select { |f| f[:kind] == :hill_chart }
    assert_equal 1, fallbacks.size, "trois instantanés, une ligne"
    assert_equal todoset.id, fallbacks.first[:recording].id
    assert_equal 3, fallbacks.first[:events].size
    assert_empty block[:targets].select { |t| t.recordable_type == "HillChartSnapshot" }
  end

  # ── LE REPLI NE S'INVITE PAS ────────────────────────────────────────────────
  #
  # « Mon activité » et le résumé quotidien par e-mail passent par le MÊME
  # moteur. Le repli par objet gouvernant y est opt-in (ISC-885) : sans le
  # drapeau, ils lisent exactement ce qu'ils lisaient hier.

  test "sans le drapeau, chaque objet du plan garde sa ligne — le résumé quotidien ne change pas" do
    plan = project_plan
    3.times { |i| plan_object(plan, i) }

    block = digest

    assert_empty Array(block[:folds])
    assert_equal 3, block[:targets].size, "trois marqueurs, trois lignes — comme avant"
  end

  test "« Mon activité » ne voit aucun repli par plan apparaître dans ses journées" do
    plan = project_plan
    3.times { |i| plan_object(plan, i) }

    # L'appel EXACT de « Mon activité » (`MyActivityController`) : `fold_creations`
    # seul, jamais `fold_ancestors`.
    days = @engine.build_days(thread, fold_creations: true)

    assert_empty Array(days.first[:wrap_up].first[:folds]),
      "le second écran ne gagne pas un repli sans qu'on l'ait décidé (ISC-885)"
    assert_equal 3, days.first[:events].size, "les événements, eux, sont tous là — on ne supprime rien"
  end

  # ── ISOLATION ───────────────────────────────────────────────────────────────
  #
  # Un repli ne doit jamais faire apparaître un projet auquel le lecteur n'a pas
  # accès. L'agrégation part de `Event.visible_to` — en SQL — et le repli refuse
  # tout ancêtre d'un autre bucket que celui de l'événement.

  test "un repli ne fait pas apparaître le plan d'un projet fermé" do
    open = project_with_plan("Design ouvert", "Plan public", access: "all_access")
    project_with_plan("Design confidentiel", "Plan secret", access: "invite_only")

    # @autre est MEMBRE du hub, pas admin, et n'est membre d'aucun des deux projets :
    # il voit le projet `all_access`, jamais l'autre.
    visible = Event.visible_to(@other_one, @hub).order(created_at: :desc, id: :desc).to_a
    blocks = @engine.wrap_up(visible, starred_ids: [], fold_ancestors: true)
    fallbacks = blocks.flat_map { |b| Array(b[:folds]) }

    assert_equal [ open.name ], blocks.map { |b| b[:project]&.name },
      "le banc n'est pas vide : le projet ouvert, lui, arrive bien jusqu'au repli"
    assert_equal [ "Plan public" ], fallbacks.map { |f| f[:recording].title },
      "le repli n'invente aucune ligne pour un projet qu'on ne voit pas"
  end

  private

  # Le fil tel que le contrôleur le sert : du plus récent au plus ancien.
  def thread
    Event.where(bucket: @project).order(created_at: :desc, id: :desc).to_a
  end

  # Le résumé du projet de ce banc, tel que l'écran Activité le construit.
  def digest(fold_ancestors: false)
    @engine.wrap_up(thread, starred_ids: [], fold_ancestors: fold_ancestors)
           .detect { |block| block[:project] == @project }
  end

  def project_plan(title: "Plan")
    Recording.compose!(bucket: @project, creator: @user, recordable: Concept.new, title: title)
  end

  # Un objet POSÉ sur le plan (ou sur l'un de ses patches) : c'est le geste que
  # Michael répète quinze fois d'affilée en dessinant une composition.
  def plan_object(parent, rank, actor: @user)
    recording = Recording.compose!(bucket: @project, creator: @user, parent: parent,
                                   recordable: PlantMarker.new(x: 0.1, y: 0.1, number: rank + 1), title: nil)
    timestamped(recording.record_event!(actor: actor, action: "created"),
             Time.current.middle_of_day - (60 - rank).minutes)
  end

  # Un projet design entier, avec son plan et trois objets posés dessus — de quoi
  # éprouver l'isolation sur des données complètes des deux côtés de la frontière.
  def project_with_plan(name, plan_title, access:)
    project = Project.create!(hub: @hub, name: name, kind: "design", creator: @user, access: access)
    plan = Recording.compose!(bucket: project, creator: @user, recordable: Concept.new, title: plan_title)
    3.times do |i|
      recording = Recording.compose!(bucket: project, creator: @user, parent: plan,
                                     recordable: PlantMarker.new(x: 0.2, y: 0.2, number: i + 1), title: nil)
      timestamped(recording.record_event!(actor: @user, action: "created"),
               Time.current.middle_of_day - (10 - i).minutes)
    end
    project
  end

  def hill_snapshot(todoset, rank)
    snapshot = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                                  recordable: HillChartSnapshot.new(positions: {}), title: nil)
    timestamped(snapshot.record_event!(actor: @user, action: "hill_charted"),
             Time.current.middle_of_day - (20 - rank).minutes)
  end

  # `compose!` ne consigne rien au fil : c'est `record_event!` qui le fait, comme
  # dans les contrôleurs. L'heure est ancrée autour de midi pour qu'un test lancé
  # près de minuit ne voie pas sa journée se couper en deux.
  def topic(title, il_y_a:)
    recording = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                                   recordable: Message.new, title: title)
    event = recording.record_event!(actor: @user, action: "created")
    timestamped(event, Time.current.middle_of_day - il_y_a)
    recording
  end

  def comment(recording, actor, il_y_a: nil, at_time: nil)
    event = recording.record_event!(actor: actor, action: "commented")
    timestamped(event, at_time || Time.current.middle_of_day - il_y_a)
    event
  end

  def timestamped(event, at_time)
    Event.where(id: event.id).update_all(created_at: at_time)
    event.reload
  end
end
