require "test_helper"

# #1062 (ISC-960/961/962/964) — LA MISE EN AVANT, VUE DE L'ÉCRAN.
#
# Trois questions, et une seule qui compte vraiment : le raccourci mène-t-il à
# L'ÉLÉMENT ? Le repli « lien vers le projet » marche toujours — il est juste
# faux, et c'est ce qui l'a rendu invisible sur la page des marque-pages et sur
# les boosts (#1040). On l'assert donc sur le `href`, jamais sur la présence du
# lien.
class SpotlightsWebTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @membre = users(:two)   # membre du hub, membre du projet
    @admin = users(:one)    # admin du hub

    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin, access: "all_access")
    @project.project_memberships.create!(user: @membre)

    board = Recording.compose!(bucket: @project, creator: @membre, recordable: MessageBoard.new, title: "Annonces")
    @message = Recording.compose!(bucket: @project, creator: @membre, parent: board,
                                  recordable: Message.new, title: "Point météo")

    todoset = Recording.compose!(bucket: @project, creator: @membre, recordable: Todoset.new, title: "Tâches")
    @todolist = Recording.compose!(bucket: @project, creator: @membre, parent: todoset,
                                   recordable: Todolist.new, title: "Semis de printemps")
    @todo = Recording.compose!(bucket: @project, creator: @membre, parent: @todolist,
                               recordable: Todo.new, title: "Commander les tuteurs")

    schedule = Recording.compose!(bucket: @project, creator: @membre, recordable: Schedule.new, title: "Agenda")
    @event = Recording.compose!(bucket: @project, creator: @membre, parent: schedule,
                                recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10)),
                                title: "Chantier taille")

    connecte(@membre)
  end

  def connecte(user)
    sign_out if Current.session
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── ISC-960 — l'entrée est écrite UNE fois, tous les types en héritent ──────

  test "le ··· de types différents porte « Mettre en avant »" do
    { "message" => message_path(@message), "tâche" => todo_path(@todo) }
      .each do |what, path|
      get path
      assert_response :success
      assert_select "[data-testid=spine-spotlight]", { count: 1 },
                    "le ··· d'un #{what} devrait porter « Mettre en avant »"
    end
  end

  test "le mode compact d'une ligne de liste porte la même entrée" do
    # La ligne d'un document dans Docs et fichiers rend le MÊME partial avec
    # `compact: true` (`vaults/_item_menu`). Si l'entrée n'était présente que
    # dans le menu plein de la page d'un élément, ce test serait rouge — et le
    # geste manquerait sur toutes les listes.
    vault = Recording.compose!(bucket: @project, creator: @membre, recordable: Vault.new, title: "Docs")
    doc = Recording.compose!(bucket: @project, creator: @membre, parent: vault,
                             recordable: Document.new, title: "Guide de plantation")

    get vault_path(vault, ancienne: 1)
    assert_response :success
    assert_select "form[action=?]", spotlight_recording_path(doc), 1,
                  "la ligne de document (mode compact) devrait porter le geste"
  end

  test "le libellé bascule quand l'élément est déjà mis en avant" do
    @message.spotlight!(by: @membre)
    get message_path(@message)
    assert_select "[data-testid=spine-unspotlight]", 1
    assert_select "[data-testid=spine-spotlight]", 0
  end

  test "une personne hors du projet ne se voit pas proposer le geste" do
    outside = User.create!(email_address: "hors-projet@example.com", password: "password-secrete")
    Membership.create!(user: outside, hub: @hub, role: "member")
    connecte(outside)

    get message_path(@message)
    assert_response :success, "le projet est all_access : la personne le VOIT"
    assert_select "[data-testid=spine-spotlight]", 0, "…mais elle n'écrit pas dedans"
  end

  test "un PATCH forgé par une personne hors du projet est refusé" do
    outside = User.create!(email_address: "forge@example.com", password: "password-secrete")
    Membership.create!(user: outside, hub: @hub, role: "member")
    connecte(outside)

    patch spotlight_recording_path(@message)
    assert_response :forbidden
    assert_not @message.reload.spotlighted?
  end

  test "le plafond de 10 tient aussi par l'écran" do
    board = @message.parent
    10.times do |i|
      Recording.compose!(bucket: @project, creator: @membre, parent: board,
                         recordable: Message.new, title: "M#{i}").spotlight!(by: @membre)
    end

    patch spotlight_recording_path(@message)
    assert_not @message.reload.spotlighted?, "la onzième est refusée par l'écran comme par l'API"
  end

  # ── ISC-961 — la section de la page du projet ───────────────────────────────

  test "aucune section quand rien n'est mis en avant" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-spotlights]", 0
    assert_no_match(/#{I18n.t("ui.spotlights_heading")}/, response.body,
                    "pas de bloc vide, pas de phrase grise : rien du tout")
  end

  test "la section liste les éléments dans l'ordre d'ancienneté de mise en avant" do
    @event.update!(spotlighted_at: 3.hours.ago, spotlighted_by: @membre)
    @todo.update!(spotlighted_at: 2.hours.ago, spotlighted_by: @membre)
    @message.update!(spotlighted_at: 1.hour.ago, spotlighted_by: @membre)

    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-spotlights]", 1

    titles = css_select("[data-testid=spotlight-row] [data-testid=spotlight-link]").map { |a| a.text.strip }
    assert_equal 3, titles.size
    assert_match(/Chantier taille/, titles[0])
    assert_match(/Commander les tuteurs/, titles[1])
    assert_match(/Point météo/, titles[2])
  end

  test "chaque raccourci mène à L'ÉLÉMENT, jamais à la page du projet" do
    [ @message, @todo, @event, @todolist ].each { |r| r.spotlight!(by: @membre) }

    get project_path(@project, ancienne: 1)
    hrefs = css_select("[data-testid=spotlight-row] [data-testid=spotlight-link]").map { |a| a["href"] }

    assert_equal 4, hrefs.size
    assert_not_includes hrefs, project_path(@project),
                        "c'est EXACTEMENT le défaut de la page des marque-pages (#1040) — on ne le rejoue pas"
    assert_includes hrefs, message_path(@message)
    assert_includes hrefs, todo_path(@todo)
    assert_includes hrefs, schedule_entry_path(@event)
    assert_includes hrefs, todolist_path(@todolist)
  end

  # 2026-10-28 — la grille d'outils est devenue une rangée d'ONGLETS, et la
  # section est le haut de l'onglet « Activité » : sous les onglets, avant le
  # fil du projet.
  test "la section se place entre les onglets et le fil du projet" do
    @project.install_tool!(kind: "vault", creator: @admin)
    @message.spotlight!(by: @membre)
    get project_path(@project, ancienne: 1)

    body = response.body
    tabs = body.index('data-testid="project-tabs"')
    section = body.index('data-testid="project-spotlights"')
    thread = body.index('id="projet-activite"')

    assert tabs && section && thread, "les trois repères doivent être présents"
    assert tabs < section, "la section suit les onglets"
    assert section < thread, "…et précède le fil"
  end

  test "un élément archivé quitte la section" do
    @message.spotlight!(by: @membre)
    @message.archive_with_children!

    get project_path(@project, ancienne: 1)
    assert_select "[data-testid=project-spotlights]", 0
  end

  # #1170 — le décor est écrit par le membre du projet fermé ; la personne
  # connectée ne l'est pas, et c'est la question du banc.
  test "un projet qu'on ne voit pas ne montre jamais ses mis en avant" do
    closed = Project.create!(hub: @hub, name: "Confidentiel", kind: "circle", creator: @admin, access: "invite_only")
    closed.project_memberships.find_or_create_by!(user: @admin)
    ecrire_en_tant_que(@admin) do
      board = Recording.compose!(bucket: closed, creator: @admin, recordable: MessageBoard.new, title: "Annonces")
      secret = Recording.compose!(bucket: closed, creator: @admin, parent: board,
                                  recordable: Message.new, title: "Secret")
      secret.spotlight!(by: @admin)
    end

    # @membre n'est pas membre de ce projet-là. La section lit à travers
    # `visible_to` : la fuite ne peut pas passer par un post-filtrage oublié.
    assert_empty Recording.visible_to(@membre, @hub).where(bucket_id: closed.id).spotlighted

    # #1170 — la PAGE s'ouvre désormais (« pas de projet secret »), en lecture
    # seule. Ce que ce banc garde : la section « Mis en avant » lit à travers
    # `visible_to`, qui n'a pas bougé — elle ne fuit donc sur aucune autre page.
    get project_path(closed, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-readonly-banner]", 1
  end

  # ── ISC-962 — la réponse Turbo : le libellé bascule, la page ne navigue pas ──

  test "le geste répond en Turbo Stream, bascule le libellé et lance l'animation" do
    patch spotlight_recording_path(@message), headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type

    assert_includes response.body, "spotlight_toggle_recording_#{@message.id}"
    assert_includes response.body, "spine-unspotlight", "le libellé a basculé sur place"
    assert_includes response.body, "spotlight-flight", "le calque d'animation part avec la réponse"
    assert_includes response.body, 'target="tn-spotlight-flight"'
  end

  test "le retrait répond en Turbo Stream et retire la ligne de la section" do
    @message.spotlight!(by: @membre)
    patch unspotlight_recording_path(@message), headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :success
    assert_includes response.body, "spine-spotlight", "le libellé est revenu à « Mettre en avant »"
    assert_not_includes response.body, "spotlight-flight", "on n'anime que la MISE en avant"
    assert_not @message.reload.spotlighted?
  end

  test "sans JavaScript, le geste redirige avec un flash et reste complet" do
    patch spotlight_recording_path(@message), headers: { "Referer" => message_path(@message) }
    assert_redirected_to message_path(@message)
    assert @message.reload.spotlighted?
    assert_equal I18n.t("flash.recordings.spotlighted"), flash[:notice]
  end

  test "le refus du plafond parle, sans Turbo comme avec" do
    board = @message.parent
    10.times do |i|
      Recording.compose!(bucket: @project, creator: @membre, parent: board,
                         recordable: Message.new, title: "M#{i}").spotlight!(by: @membre)
    end

    patch spotlight_recording_path(@message), headers: { "Referer" => message_path(@message) }
    assert_redirected_to message_path(@message)
    assert_equal I18n.t("flash.recordings.spotlight_cap", cap: Recording::SPOTLIGHT_CAP), flash[:alert]
  end

  # ── ISC-964 — ça se trace, ça ne notifie pas ───────────────────────────────

  test "le geste laisse un Event lisible dans l'activité du projet et n'envoie aucun mail" do
    assert_no_enqueued_emails do
      assert_difference -> { Event.where(bucket: @project, action: "spotlighted").count }, 1 do
        patch spotlight_recording_path(@message)
      end
    end

    # `shared/_activity_feed` rend la PHRASE (→ `activity_summary`) : c'est là
    # que se lit le verbe français, pas dans le résumé de `/activity` qui compte
    # les objets touchés.
    #
    # ISC-883 (#1031) — CE BANC A CHANGÉ DE SURFACE, pas d'objet. Il lisait le
    # fil sur l'ACCUEIL ; l'accueil ne le rend plus (décision Michael du
    # 2026-09-02, on y accède par le lien « Activité »). Le partial, lui, vit
    # toujours, et la page d'un dossier (écran React) en sert la même phrase par
    # son API : c'est là qu'on la lit. Ranger le projet dans un dossier est le seul ajout.
    folder = @hub.folders.create!(name: "Chantiers")
    @project.update!(folder: folder)

    get "/api/v1/my/folders/#{folder.id}", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    texts = JSON.parse(response.body).dig("my_folder", "activite").map { |a| a["texte"] }
    assert(texts.any? { |t| t.match?(/a mis en avant/) }, texts.inspect)
  end
end
