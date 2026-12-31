require "test_helper"
require "zip"

# #813 — LA RÉVERSIBILITÉ. Un hub ne pouvait pas récupérer son contenu hors de
# l'application : ni ses messages, ni ses documents, ni ses tâches, ni ses
# fichiers. Pour une ASBL, c'est un enjeu de gouvernance avant d'être une
# fonctionnalité — le jour où Terranova ne convient plus, le travail de
# l'association doit pouvoir sortir avec elle.
class HubExportTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def fill_in_data!(hub, name, title)
    project = Project.create!(hub: hub, name: name, kind: "circle", creator: @admin, access: "all_access")
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    Recording.compose!(bucket: project, creator: @admin, parent: board,
                       recordable: Message.new(body: "<div>#{title}</div>"), title: title)
    project
  end

  def entries(export)
    Tempfile.create([ "export", ".zip" ]) do |f|
      f.binmode
      f.write(export.archive.download)
      f.flush
      Zip::File.open(f.path) { |zip| return zip.entries.map(&:name) }
    end
  end

  def content(export, name)
    Tempfile.create([ "export", ".zip" ]) do |f|
      f.binmode
      f.write(export.archive.download)
      f.flush
      Zip::File.open(f.path) { |zip| return zip.read(name).force_encoding("UTF-8") }
    end
  end

  # ── L'archive ───────────────────────────────────────────────────────────────
  test "l'export produit une archive HTML navigable, un dossier par projet" do
    fill_in_data!(@hub, "Verger nord", "Plan de plantation")
    fill_in_data!(@hub, "Cursus 2027", "Programme de la session")

    export = @hub.hub_exports.create!(requester: @admin)
    HubExportJob.perform_now(export.id)

    export.reload
    assert_equal "ready", export.status
    assert export.archive.attached?
    assert_equal 4, export.recordings_count, "deux tableaux de messages + deux messages"

    names = entries(export)
    assert_includes names, "index.html", "une porte d'entrée à la racine"
    assert names.any? { |n| n.match?(%r{\Aprojets/\d+-verger-nord/index\.html\z}) }
    assert names.any? { |n| n.match?(%r{\Aprojets/\d+-cursus-2027/index\.html\z}) }

    root = content(export, "index.html")
    assert_includes root, "Verger nord"
    assert_includes root, "Cursus 2027"

    page = names.find { |n| n.include?("plan-de-plantation") }
    assert page, "le message a sa page"
    assert_includes content(export, page), "Plan de plantation"
  end

  # LE test d'isolation : une archive qui contiendrait le contenu d'un autre hub
  # serait une fuite livrée en pièce jointe.
  test "l'archive ne contient RIEN d'un autre hub" do
    fill_in_data!(@hub, "Verger nord", "Plan de plantation")
    fill_in_data!(@other_hub, "Horta catalana", "Secret catalan")

    export = @hub.hub_exports.create!(requester: @admin)
    HubExportJob.perform_now(export.id)

    names = entries(export.reload).join("\n")
    body = names.split("\n").select { |n| n.end_with?(".html") }.map { |n| content(export, n) }.join("\n")

    assert_no_match(/horta/i, names)
    assert_no_match(/Secret catalan/, body)
    assert_match(/verger-nord/, names)
  end

  test "les projets ARCHIVÉS sont dans l'archive, la corbeille non" do
    fill_in_data!(@hub, "Actif", "Message actif")
    range = fill_in_data!(@hub, "Range", "Message rangé")
    range.update!(status: "archived")
    discarded = fill_in_data!(@hub, "Jete", "Message jeté")
    discarded.update!(status: "trashed")

    export = @hub.hub_exports.create!(requester: @admin)
    HubExportJob.perform_now(export.id)

    names = entries(export.reload).join("\n")
    assert_match(/-actif\//, names)
    assert_match(/-range\//, names, "un projet rangé fait partie de ce que l'association a produit")
    assert_no_match(/-jete\//, names, "ce qu'on a jeté ne ressort pas")
  end

  test "un recording mis à la corbeille ne sort pas de l'archive" do
    project = fill_in_data!(@hub, "Verger nord", "Gardé")
    board = project.tools.find_by(kind: "message_board").root_recording
    discarded = Recording.compose!(bucket: project, creator: @admin, parent: board,
                              recordable: Message.new, title: "Jeté à la corbeille")
    discarded.update!(status: "trashed")

    export = @hub.hub_exports.create!(requester: @admin)
    HubExportJob.perform_now(export.id)

    names = entries(export.reload).join("\n")
    assert_match(/garde/, names)
    assert_no_match(/jete-a-la-corbeille/, names)
  end

  test "les pièces jointes voyagent avec leur projet" do
    project = fill_in_data!(@hub, "Verger nord", "Plan de plantation")
    vault = project.install_tool!(kind: "vault", creator: @admin).root_recording
    upload = Recording.compose!(bucket: project, creator: @admin, parent: vault,
                                recordable: Upload.new, title: "Plan cadastral")
    upload.recordable.file.attach(io: StringIO.new("des octets"), filename: "cadastre.txt", content_type: "text/plain")

    export = @hub.hub_exports.create!(requester: @admin)
    HubExportJob.perform_now(export.id)

    export.reload
    assert_equal 1, export.attachments_count
    file = entries(export).find { |n| n.include?("/fichiers/") && n.end_with?("cadastre.txt") }
    assert file, "le fichier est dans le dossier « fichiers » de son projet"
    assert_equal "des octets", content(export, file)
  end

  # ── Le cycle de vie ─────────────────────────────────────────────────────────
  test "l'admin est prévenu dans l'application quand l'archive est prête" do
    fill_in_data!(@hub, "Verger nord", "Plan")
    export = @hub.hub_exports.create!(requester: @admin)

    assert_difference -> { Notification.where(recipient: @admin, kind: "hub_export_ready").count }, 1 do
      HubExportJob.perform_now(export.id)
    end
    assert_equal @hub, Notification.where(kind: "hub_export_ready").last.hub
  end

  test "un export qui échoue le dit au lieu de rester « en cours » pour toujours" do
    export = @hub.hub_exports.create!(requester: @admin)

    original = HubExportJob.instance_method(:build)
    HubExportJob.define_method(:build) { |_| raise "disque plein" }
    begin
      assert_raises(RuntimeError) { HubExportJob.perform_now(export.id) }
    ensure
      HubExportJob.define_method(:build, original)
    end

    export.reload
    assert_equal "failed", export.status
    assert_match(/disque plein/, export.error_message)
  end

  test "une archive périmée n'est plus téléchargeable" do
    fill_in_data!(@hub, "Verger nord", "Plan")
    export = @hub.hub_exports.create!(requester: @admin)
    HubExportJob.perform_now(export.id)

    assert export.reload.downloadable?
    export.update!(expires_at: 1.hour.ago)
    assert_not export.downloadable?

    get hub_settings_export_path(export)
    assert_redirected_to hub_settings_exports_path
    assert flash[:alert].present?
  end

  # ── L'écran ─────────────────────────────────────────────────────────────────
  test "le lancement d'un export met son job en file ; l'écran React le lit par l'API" do
    assert_difference -> { HubExport.count }, 1 do
      post hub_settings_exports_path
    end
    assert_redirected_to hub_settings_exports_path
    assert_enqueued_jobs 1, only: HubExportJob

    get "/api/v1/my/hub/settings/exports"
    assert_equal 1, response.parsed_body["hub_settings_exports"]["exports"].size
  end

  test "on ne lance pas deux exports à la fois" do
    @hub.hub_exports.create!(requester: @admin, status: "running")

    assert_no_difference -> { HubExport.count } do
      post hub_settings_exports_path
    end
    assert flash[:alert].present?
  end

  test "l'Adminland porte la carte de l'export" do
    get hub_settings_root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=hub-settings-exports-link][href=?]", "/app/hub/settings/exports"
  end

  # ── L'accès ─────────────────────────────────────────────────────────────────
  test "un non-admin n'atteint ni l'écran ni le lancement" do
    sign_in_as @member
    post switch_hub_path(@hub)

    get hub_settings_exports_path
    assert_redirected_to root_path

    assert_no_difference -> { HubExport.count } do
      post hub_settings_exports_path
    end
  end

  test "l'export d'un autre hub est introuvable depuis celui-ci" do
    foreign = @other_hub.hub_exports.create!(requester: @admin, status: "ready")

    # `find` sur `current_hub.hub_exports` lève RecordNotFound, que Rails rend en
    # 404 dans le banc — c'est la réponse qui compte, pas l'exception.
    get hub_settings_export_path(foreign)
    assert_response :not_found
  end
end
