require "test_helper"

# ISC-440 — les GESTES de la spine par l'API, pas seulement ses champs.
#
# `PATCH /recordings/:id` ne connaissait que titre, corps, échéance et complétion.
# Commenter, booster, s'abonner, marquer lu, archiver et restaurer sont pourtant
# écrits UNE fois sur `Recording` et hérités par les 34 recordables : c'est le
# dividende annoncé de « tout est un Recording », et il n'était pas encaissé.
#
# Chaque geste APPELLE la méthode du modèle. Une API qui écrirait la table à la
# main produirait des données correctes et un fil d'activité muet.
class ApiRecordingGesturesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                  recordable: Message.new, title: "Point météo")
  end

  # ── Commenter ──────────────────────────────────────────────────────────────

  test "commenter un recording par l'API" do
    assert_difference -> { @message.comments.count }, 1 do
      post "/api/v1/recordings/#{@message.id}/comments",
           params: { body: "<div>Bien reçu</div>" }, headers: @auth, as: :json
    end
    assert_response :created

    corps = JSON.parse(response.body)
    assert_equal "Comment", corps.dig("recording", "recordable_type")
  end

  test "un commentaire sans corps est refusé" do
    assert_no_difference -> { @message.comments.count } do
      post "/api/v1/recordings/#{@message.id}/comments", params: { body: "" }, headers: @auth, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "body_required", JSON.parse(response.body).dig("error", "code")
  end

  test "commenter passe par le modèle, donc laisse une trace au journal" do
    # C'est tout l'intérêt d'appeler `comment!` plutôt que d'insérer la ligne :
    # l'activité, les abonnements et les @mentions en dépendent.
    assert_difference -> { Event.where(target: @message).count }, 1 do
      post "/api/v1/recordings/#{@message.id}/comments",
           params: { body: "<div>Noté</div>" }, headers: @auth, as: :json
    end
  end

  # ── Booster ────────────────────────────────────────────────────────────────

  test "booster puis retirer son boost" do
    assert_difference -> { @message.boosts.count }, 1 do
      post "/api/v1/recordings/#{@message.id}/boost", params: { content: "🚀" }, headers: @auth, as: :json
    end
    assert_response :created
    assert_equal "🚀", @message.boosts.last.content

    assert_difference -> { @message.boosts.count }, -1 do
      delete "/api/v1/recordings/#{@message.id}/boost", headers: @auth, as: :json
    end
    assert_response :no_content
  end

  test "le boost par défaut est 🙌, comme dans l'interface" do
    post "/api/v1/recordings/#{@message.id}/boost", headers: @auth, as: :json
    assert_equal "🙌", @message.boosts.last.content
  end

  test "on ne retire que SON boost" do
    @message.boost!(booster: @autre, content: "👏")

    delete "/api/v1/recordings/#{@message.id}/boost", headers: @auth, as: :json
    assert_response :not_found
    assert_equal 1, @message.boosts.count, "le boost d'un autre reste intact"
  end

  # ── Suivre, marquer lu ─────────────────────────────────────────────────────

  test "s'abonner puis se désabonner" do
    post "/api/v1/recordings/#{@message.id}/subscription", headers: @auth, as: :json
    assert_response :no_content
    assert @message.subscribed?(@user)

    delete "/api/v1/recordings/#{@message.id}/subscription", headers: @auth, as: :json
    assert_response :no_content
    assert_not @message.reload.subscribed?(@user)
  end

  test "marquer lu" do
    assert_not @message.read_by?(@user)
    post "/api/v1/recordings/#{@message.id}/read", headers: @auth, as: :json
    assert_response :no_content
    assert @message.reload.read_by?(@user)
  end

  # ── Archiver, restaurer ────────────────────────────────────────────────────

  test "archiver puis restaurer" do
    post "/api/v1/recordings/#{@message.id}/archive", headers: @auth, as: :json
    assert_response :success
    assert_equal "archived", @message.reload.status

    post "/api/v1/recordings/#{@message.id}/restore", headers: @auth, as: :json
    assert_response :success
    assert_equal "active", @message.reload.status
  end

  test "restaurer ce qui est à la corbeille" do
    # `DELETE /recordings/:id` met à la corbeille (il n'efface pas) : sans
    # `restore`, l'API pouvait jeter sans pouvoir reprendre.
    delete "/api/v1/recordings/#{@message.id}", headers: @auth, as: :json
    assert_equal "trashed", @message.reload.status

    post "/api/v1/recordings/#{@message.id}/restore", headers: @auth, as: :json
    assert_response :success
    assert_equal "active", @message.reload.status
  end

  # ── Portée et accès ────────────────────────────────────────────────────────

  test "les gestes exigent le scope projecto" do
    planto = ApiToken.create!(user: @user, hub: @hub, name: "planto", scopes: %w[planto])
    post "/api/v1/recordings/#{@message.id}/boost",
         headers: { "Authorization" => "Bearer #{planto.raw_token}" }, as: :json
    assert_response :forbidden
  end

  test "un geste ne franchit pas la frontière du hub" do
    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @user)
    board = cat.install_tool!(kind: "message_board", name: "Avisos", creator: @user).root_recording
    ailleurs = Recording.compose!(bucket: cat, creator: @user, parent: board,
                                  recordable: Message.new, title: "Privé")

    post "/api/v1/recordings/#{ailleurs.id}/boost", headers: @auth, as: :json
    assert_response :not_found
    assert_equal 0, ailleurs.boosts.count
  end

  # ── Assigner ───────────────────────────────────────────────────────────────

  test "assigner une tâche par l'API" do
    @project.project_memberships.create!(user: @autre)
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Plantation")
    tache = Recording.compose!(bucket: @project, creator: @user, parent: liste,
                               recordable: Todo.new, title: "Commander les plants")

    patch "/api/v1/recordings/#{tache.id}/assignees",
          params: { assignee_ids: [ @autre.id ] }, headers: @auth, as: :json
    assert_response :success
    assert_equal [ @autre.id ], tache.recordable.reload.assignee_ids

    # PATCH REMPLACE la liste : le geste est idempotent, comme dans l'interface.
    patch "/api/v1/recordings/#{tache.id}/assignees",
          params: { assignee_ids: [] }, headers: @auth, as: :json
    assert_empty tache.recordable.reload.assignee_ids
  end

  test "on n'assigne pas quelqu'un qui n'est pas du projet" do
    # Une tâche assignée à quelqu'un sans accès au projet lui poserait une tâche
    # INVISIBLE dans « Mes tâches ». L'interface ne l'offre pas ; l'API doit le
    # refuser, sinon la règle ne tient que par l'écran.
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Plantation")
    tache = Recording.compose!(bucket: @project, creator: @user, parent: liste,
                               recordable: Todo.new, title: "Commander")

    patch "/api/v1/recordings/#{tache.id}/assignees",
          params: { assignee_ids: [ @autre.id ] }, headers: @auth, as: :json

    assert_response :unprocessable_content
    assert_equal "not_project_members", JSON.parse(response.body).dig("error", "code")
    assert_empty tache.recordable.reload.assignee_ids
  end

  test "sur un projet ouvert à tout le hub, on assigne un membre du hub qui n'a pas rejoint le projet" do
    # Michael, 2026-10-31 : tout le hub VOIT un projet `all_access`, donc la
    # tâche n'est invisible pour personne du hub.
    @project.update!(access: "all_access")
    Membership.find_or_create_by!(hub: @hub, user: @autre)
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Plantation")
    tache = Recording.compose!(bucket: @project, creator: @user, parent: liste,
                               recordable: Todo.new, title: "Commander")
    assert_not @project.members.include?(@autre)

    patch "/api/v1/recordings/#{tache.id}/assignees",
          params: { assignee_ids: [ @autre.id ] }, headers: @auth, as: :json

    assert_response :success
    assert_equal [ @autre.id ], tache.recordable.reload.assignee_ids
  end

  test "même ouvert à tout le hub, on n'assigne pas quelqu'un d'un autre hub" do
    @project.update!(access: "all_access")
    etranger = User.create!(email_address: "ailleurs-#{SecureRandom.hex(3)}@example.org", password: "secret-123456",
                            first_name: "Hors", last_name: "Hub")
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Plantation")
    tache = Recording.compose!(bucket: @project, creator: @user, parent: liste,
                               recordable: Todo.new, title: "Commander")

    patch "/api/v1/recordings/#{tache.id}/assignees",
          params: { assignee_ids: [ etranger.id ] }, headers: @auth, as: :json

    assert_response :unprocessable_content
    assert_equal "not_project_members", JSON.parse(response.body).dig("error", "code")
  end

  test "assigner ce qui ne s'assigne pas est refusé" do
    patch "/api/v1/recordings/#{@message.id}/assignees",
          params: { assignee_ids: [ @user.id ] }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "assignable_only", JSON.parse(response.body).dig("error", "code")
  end

  # ── Déplacer une carte ─────────────────────────────────────────────────────

  test "déplacer une carte vers une autre colonne" do
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonnes = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).to_a
    depart = colonnes.first
    carte = Recording.compose!(bucket: @project, creator: @user, parent: depart,
                               recordable: Card.new, title: "Planter la haie")
    arrivee = colonnes.find { |c| c.id != depart.id && c.recordable.normal? } || colonnes.last

    patch "/api/v1/recordings/#{carte.id}/column",
          params: { card_column_id: arrivee.id }, headers: @auth, as: :json
    assert_response :success
    assert_equal arrivee.id, carte.reload.parent_id
  end

  test "entrer dans « Terminé » horodate la complétion, en sortir l'efface" do
    # C'est la règle que l'API aurait perdue si elle avait réécrit le geste :
    # la complétion d'une carte EST son appartenance à la colonne Terminé.
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonnes = table.children.where(recordable_type: "CardColumn").active.to_a
    termine = colonnes.find { |c| c.recordable.done? }
    depart = colonnes.find { |c| c.recordable.triage? } || colonnes.first
    carte = Recording.compose!(bucket: @project, creator: @user, parent: depart,
                               recordable: Card.new, title: "Planter la haie")

    patch "/api/v1/recordings/#{carte.id}/column", params: { card_column_id: termine.id }, headers: @auth, as: :json
    assert_not_nil carte.recordable.reload.completed_at

    patch "/api/v1/recordings/#{carte.id}/column", params: { card_column_id: depart.id }, headers: @auth, as: :json
    assert_nil carte.recordable.reload.completed_at
  end

  test "un déplacement laisse sa trace datée au fil" do
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonnes = table.children.where(recordable_type: "CardColumn").active.to_a
    carte = Recording.compose!(bucket: @project, creator: @user, parent: colonnes.first,
                               recordable: Card.new, title: "Planter la haie")

    assert_difference -> { Event.where(target: carte, action: "moved").count }, 1 do
      patch "/api/v1/recordings/#{carte.id}/column",
            params: { card_column_id: colonnes.last.id }, headers: @auth, as: :json
    end
  end

  test "on ne déplace pas une carte vers la colonne d'un autre tableau" do
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    autre_table = @project.install_tool!(kind: "card_table", name: "Autre tableau", creator: @user).root_recording
    carte = Recording.compose!(bucket: @project, creator: @user,
                               parent: table.children.where(recordable_type: "CardColumn").active.first,
                               recordable: Card.new, title: "Planter la haie")
    ailleurs = autre_table.children.where(recordable_type: "CardColumn").active.first

    patch "/api/v1/recordings/#{carte.id}/column", params: { card_column_id: ailleurs.id }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "column_of_same_table_required", JSON.parse(response.body).dig("error", "code")
  end

  test "seule une carte se déplace de colonne" do
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonne = table.children.where(recordable_type: "CardColumn").active.first

    patch "/api/v1/recordings/#{@message.id}/column", params: { card_column_id: colonne.id }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "card_only", JSON.parse(response.body).dig("error", "code")
  end

  # ── Poser une colonne : l'API ne contourne pas la matrice (ISC-121) ─────────
  #
  # L'écran ne sait poser que des colonnes DE TRAVAIL (`card_columns#create` code
  # `kind: "normal"` en dur). L'API lisait le genre chez l'appelant : un jeton
  # posait donc un second « Terminé », que la matrice rendait ensuite
  # INDESTRUCTIBLE — ni renommable, ni archivable, ni supprimable — et qui rendait
  # la complétion (ISC-122 : appartenir à la colonne Terminé) ambiguë.

  test "l'API pose une colonne de TRAVAIL, quel que soit le genre demandé (ISC-121)" do
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording

    %w[triage not_now done].each do |genre|
      post "/api/v1/recordings", headers: @auth, as: :json, params: {
        project_id: @project.id, parent_id: table.id, type: "CardColumn", title: "Faux #{genre}", kind: genre
      }
      assert_response :created, "l'appel doit aboutir — c'est le GENRE qui est ignoré, pas la colonne"
      posee = Recording.find(JSON.parse(response.body).dig("recording", "id"))
      assert_equal "normal", posee.recordable.kind,
                   "le genre système demandé (#{genre}) ne doit pas être honoré"
    end

    kinds = table.reload.children.where(recordable_type: "CardColumn").active.includes(:recordable)
                 .map { |c| c.recordable.kind }
    assert_equal 1, kinds.count("done"), "le tableau ne peut avoir qu'une colonne « Terminé »"
    assert_equal 1, kinds.count("triage")
    assert_equal 1, kinds.count("not_now")
  end

  test "la spine refuse une seconde colonne système, sous un code nommé (ISC-121)" do
    # Garde de fond, sous la garde du contrôleur : même si un appelant atteignait
    # `Recording.compose!` avec un genre système, le tableau le refuse.
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    erreur = assert_raises(ActiveRecord::RecordInvalid) do
      Recording.compose!(bucket: @project, creator: @user, parent: table,
                         recordable: CardColumn.new(kind: "done"), title: "Terminé bis")
    end
    assert_includes erreur.record.errors.details[:base].map { |d| d[:error] }, :card_column_system_kind_taken
    assert_includes Recording::ERROR_CODES, :card_column_system_kind_taken,
                    "le code doit être au registre pour sortir nommé de l'API (#704)"
  end

  # ── Déplacer / copier vers un autre projet ─────────────────────────────────

  test "déplacer un message atterrit dans le message board du projet cible" do
    cible = Project.create!(hub: @hub, name: "Chantier verger", kind: "circle", creator: @user)
    cible.project_memberships.create!(user: @user)

    patch "/api/v1/recordings/#{@message.id}/move",
          params: { target_project_id: cible.id }, headers: @auth, as: :json
    assert_response :success

    @message.reload
    assert_equal cible.id, @message.bucket_id
    # Le MÊME outil, installé au besoin : sans cette règle, tout atterrissait
    # sous le message board quel que soit le type.
    assert_equal "MessageBoard", @message.parent.recordable_type
    assert_equal cible.id, @message.parent.bucket_id
  end

  test "déplacer emmène la descendance : un commentaire ne reste pas derrière" do
    commentaire = @message.comment!(creator: @user, body: "<div>Noté</div>")
    cible = Project.create!(hub: @hub, name: "Chantier verger", kind: "circle", creator: @user)

    patch "/api/v1/recordings/#{@message.id}/move",
          params: { target_project_id: cible.id }, headers: @auth, as: :json

    assert_equal cible.id, commentaire.reload.bucket_id,
      "un commentaire laissé dans l'ancien projet resterait visible à ses membres"
  end

  test "copier laisse l'original en place" do
    cible = Project.create!(hub: @hub, name: "Chantier verger", kind: "circle", creator: @user)
    @message.recordable.update!(body: "<div>Trois semaines sans pluie</div>")

    assert_difference -> { Recording.where(recordable_type: "Message").count }, 1 do
      post "/api/v1/recordings/#{@message.id}/copy",
           params: { target_project_id: cible.id }, headers: @auth, as: :json
    end
    assert_response :created

    assert_equal @project.id, @message.reload.bucket_id, "l'original ne bouge pas"
    copie = Recording.where(recordable_type: "Message").order(:created_at).last
    assert_equal cible.id, copie.bucket_id
    assert_match "Trois semaines", copie.recordable.body.to_s
  end

  test "on ne copie pas ce dont la copie n'a pas de sens" do
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    evenement = Recording.compose!(bucket: @project, creator: @user, parent: schedule,
                                   recordable: ScheduleEntry.new(starts_at: 2.days.from_now), title: "Atelier")
    cible = Project.create!(hub: @hub, name: "Chantier verger", kind: "circle", creator: @user)

    post "/api/v1/recordings/#{evenement.id}/copy",
         params: { target_project_id: cible.id }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "not_copyable", JSON.parse(response.body).dig("error", "code")
  end

  test "on ne déplace pas vers un projet hors de portée" do
    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @user)

    patch "/api/v1/recordings/#{@message.id}/move",
          params: { target_project_id: cat.id }, headers: @auth, as: :json
    assert_response :not_found
    assert_equal @project.id, @message.reload.bucket_id
  end
end
