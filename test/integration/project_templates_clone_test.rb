require "test_helper"

# #809 — « Save as a project template ». Deux défauts, et ils se tenaient.
#
# Le menu basculait `is_template` sur le projet LUI-MÊME : « enregistrer comme
# modèle » voulait dire « transformer ce projet en modèle et le perdre de vue ».
# Et `create_from_template` ne clonait QUE les to-dos : un modèle qui portait son
# message d'accueil, sa fiche technique, ses colonnes de cartes et son déroulé de
# journée renaissait avec ses outils vides. Le modèle promettait un projet prêt à
# l'emploi et livrait un squelette.
class ProjectTemplatesCloneTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @source = Project.create!(hub: @hub, name: "Formation type", kind: "circle",
                              creator: @user, access: "all_access")
    @source.project_memberships.find_or_create_by!(user: @user)
  end

  def garnir!
    board = @source.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: @source, creator: @user, parent: board,
                       recordable: Message.new(body: "<div>Bienvenue au cursus.</div>"), title: "Mot d'accueil")

    coffre = @source.install_tool!(kind: "vault", creator: @user).root_recording
    dossier = Recording.compose!(bucket: @source, creator: @user, parent: coffre,
                                 recordable: Vault.new, title: "Supports")
    Recording.compose!(bucket: @source, creator: @user, parent: dossier,
                       recordable: Document.new(body: "<div>Liste du matériel.</div>"), title: "Fiche technique")

    @table = @source.install_tool!(kind: "card_table", creator: @user).root_recording
    faite = @table.children.where(recordable_type: "CardColumn").find { |c| c.recordable.kind == "done" }
    Recording.compose!(bucket: @source, creator: @user, parent: faite,
                       recordable: Card.new(content: "<div>Réserver la salle.</div>"), title: "Réserver la salle")

    agenda = @source.install_tool!(kind: "schedule", creator: @user).root_recording
    Recording.compose!(bucket: @source, creator: @user, parent: agenda,
                       recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 12, 9, 0),
                                                     ends_at: Time.zone.local(2026, 9, 12, 17, 0),
                                                     location: "Les 4 Sources"),
                       title: "Journée 1")

    todos = @source.install_tool!(kind: "todoset", creator: @user).root_recording
    liste = Recording.compose!(bucket: @source, creator: @user, parent: todos,
                               recordable: Todolist.new, title: "Préparation")
    Recording.compose!(bucket: @source, creator: @user, parent: liste,
                       recordable: Todo.new(notes: "<div>Chez le pépiniériste.</div>", due_on: Date.new(2026, 9, 1)),
                       title: "Commander les plants")
  end

  # ── Le geste : une COPIE ────────────────────────────────────────────────────
  test "« Enregistrer comme modèle » crée une copie, et l'original ne bouge pas" do
    garnir!

    assert_difference -> { Project.where(is_template: true).count }, 1 do
      post save_as_template_project_path(@source)
    end
    assert_redirected_to hub_settings_templates_path

    modele = Project.where(is_template: true).order(:id).last
    assert_equal I18n.t("ui.template_copy_name", name: "Formation type"), modele.name

    @source.reload
    assert_not @source.is_template?, "l'original reste un projet"
    assert_equal "active", @source.status
  end

  test "le menu porte le geste de copie, et plus la bascule is_template" do
    get project_path(@source, ancienne: 1)
    assert_response :success
    bouton = css_select("[data-testid=project-save-as-template]").sole
    formulaire = bouton.ancestors("form").first
    assert_equal save_as_template_project_path(@source), formulaire["action"]
    assert formulaire["data-turbo-confirm"].present?

    # La bascule d'avant visait `PATCH /projects/:id` avec `is_template`.
    assert_no_match(/name="project\[is_template\]"/, response.body)
  end

  test "un projet qui est déjà un modèle n'offre pas le geste" do
    @source.update!(is_template: true)

    get project_path(@source, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-save-as-template]", 0
  end

  # ── La fidélité du clone ────────────────────────────────────────────────────
  test "instancier un modèle rejoue messages, documents, cartes, événements et to-dos" do
    garnir!
    @source.update!(is_template: true)

    post from_template_projects_path, params: { template_id: @source.id, name: "Cursus 2027" }
    clone = @hub.projects.find_by!(name: "Cursus 2027")

    # Les outils, avec le nom d'instance du modèle.
    assert_equal @source.tools.pluck(:kind).sort, clone.tools.pluck(:kind).sort
    assert_equal "Annonces", clone.tools.find_by(kind: "message_board").name

    message = clone.recordings.where(recordable_type: "Message").sole
    assert_equal "Mot d'accueil", message.title
    assert_match(/Bienvenue au cursus/, message.recordable.body.to_s)

    dossier = clone.recordings.where(recordable_type: "Vault").find { |v| v.title == "Supports" }
    assert dossier, "le sous-dossier du coffre est rejoué"
    document = clone.recordings.where(recordable_type: "Document").sole
    assert_equal dossier, document.parent, "le document reste DANS son dossier"
    assert_match(/Liste du matériel/, document.recordable.body.to_s)

    evenement = clone.recordings.where(recordable_type: "ScheduleEntry").sole
    assert_equal "Journée 1", evenement.title
    assert_equal Time.zone.local(2026, 9, 12, 9, 0), evenement.recordable.starts_at
    assert_equal "Les 4 Sources", evenement.recordable.location

    todo = clone.recordings.where(recordable_type: "Todo").sole
    assert_equal "Commander les plants", todo.title
    assert_match(/pépiniériste/, todo.recordable.notes.to_s, "les notes suivent la tâche")
    assert_nil todo.recordable.due_on, "un clone naît neuf : pas d'échéance héritée"
  end

  # ISC-1038 (#1161) — un événement ANNULÉ ne se duplique pas. Le modèle propose
  # ce qui doit avoir lieu ; recopier une journée qu'on vient d'annuler ferait
  # renaître, dans chaque projet instancié, une date que personne ne tiendra.
  test "un événement annulé du modèle n'est pas recopié dans le clone" do
    garnir!
    agenda = @source.tools.find_by(kind: "schedule").root_recording
    annule = Recording.compose!(bucket: @source, creator: @user, parent: agenda,
                                recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 20, 9, 0)),
                                title: "Journée annulée")
    annule.recordable.cancel!(@user)
    @source.update!(is_template: true)

    post from_template_projects_path, params: { template_id: @source.id, name: "Cursus 2028" }
    clone = @hub.projects.find_by!(name: "Cursus 2028")

    titres = clone.recordings.where(recordable_type: "ScheduleEntry").pluck(:title)
    assert_equal [ "Journée 1" ], titres
  end

  # Parité Basecamp : un modèle propose du travail à faire, il ne prétend pas
  # qu'il est déjà terminé.
  test "les cartes du modèle atterrissent toutes dans Triage" do
    garnir!
    @source.update!(is_template: true)

    post from_template_projects_path, params: { template_id: @source.id, name: "Cursus 2027" }
    clone = @hub.projects.find_by!(name: "Cursus 2027")

    carte = clone.recordings.where(recordable_type: "Card").sole
    assert_equal "triage", carte.parent.recordable.kind,
      "la carte était en « Terminé » dans le modèle ; elle renaît en Triage"
  end

  test "les colonnes du modèle remplacent celles de l'installation" do
    table = @source.install_tool!(kind: "card_table", creator: @user).root_recording
    Recording.compose!(bucket: @source, creator: @user, parent: table,
                       recordable: CardColumn.new(kind: "normal"), title: "En relecture")
    @source.update!(is_template: true)

    post from_template_projects_path, params: { template_id: @source.id, name: "Cursus 2027" }
    clone = @hub.projects.find_by!(name: "Cursus 2027")

    titres = clone.recordings.where(recordable_type: "CardColumn").map(&:title)
    assert_equal 5, titres.size, "quatre colonnes d'installation + celle du modèle, sans doublon"
    assert_includes titres, "En relecture"
  end

  # ── Ce qui n'est PAS copié ──────────────────────────────────────────────────
  test "les personnes du modèle ne sont pas copiées" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    @source.project_memberships.find_or_create_by!(user: autre)
    @source.update!(is_template: true)

    post from_template_projects_path, params: { template_id: @source.id, name: "Cursus 2027" }
    clone = @hub.projects.find_by!(name: "Cursus 2027")

    assert_not_includes clone.members, autre, "seule la personne qui instancie devient membre"
    assert_includes clone.members, @user
  end

  # ── Tout ou rien ────────────────────────────────────────────────────────────
  test "une instanciation qui échoue en cours de route ne laisse aucun projet" do
    garnir!
    @source.update!(is_template: true)

    # Minitest 6 ne livre plus `minitest/mock` : le remplacement de méthode est
    # écrit à la main, et restauré dans un `ensure` pour ne pas contaminer le
    # reste du banc.
    original = Project.method(:clone_tool_content)
    Project.define_singleton_method(:clone_tool_content) { |*| raise ActiveRecord::RecordInvalid, Project.new }

    begin
      assert_no_difference -> { Project.count } do
        assert_raises(ActiveRecord::RecordInvalid) do
          Project.create_from_template(@source, hub: @hub, name: "Cursus raté", creator: @user)
        end
      end
    ensure
      Project.define_singleton_method(:clone_tool_content, original)
    end

    assert_nil @hub.projects.find_by(name: "Cursus raté")
    assert Project.method(:clone_tool_content).owner == original.owner, "la méthode d'origine est bien revenue"
  end
end
