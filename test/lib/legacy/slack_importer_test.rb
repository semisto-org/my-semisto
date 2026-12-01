require "test_helper"

# #1426 — l'historique Slack dans les salons Chat. Un export minuscule, écrit
# dans un dossier temporaire au format exact de Slack, et la table de
# correspondance au format de l'artifact.
class Legacy::SlackImporterTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @autre.email_aliases.create!(email_address: "ancienne@semisto.test")

    @qg = projet("QG")
    @barsy = projet("Barsy")
    @dir = Dir.mktmpdir("slack-export")
  end

  teardown { FileUtils.rm_rf(@dir) }

  def projet(nom)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @moi)
    [ @moi, @autre ].each { |u| p.project_memberships.create!(user: u) }
    p
  end

  def ecrire(chemin, contenu)
    path = File.join(@dir, chemin)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JSON.generate(contenu))
  end

  def export!
    ecrire "users.json", [
      { id: "UMOI", name: "moi", real_name: "Moi", profile: { email: "moi@slack.test" } },
      { id: "UAUTRE", name: "autre", real_name: "Autre", profile: { email: "ancienne@semisto.test" } },
      { id: "UDEMO", name: "demo", real_name: "Demo User", profile: { email: "demo@slack.test" } }
    ]
    ecrire "channels.json", [ { id: "CGEN", name: "general" }, { id: "CLIFE", name: "life" }, { id: "CBARSY", name: "projet-barsy" } ]
    ecrire "general/2024-01-01.json", [
      { type: "message", user: "UMOI", text: "Bonjour <@UAUTRE> &amp; bienvenue", ts: "1704099600.000100" },
      { type: "message", subtype: "channel_join", user: "UAUTRE", text: "<@UAUTRE> a rejoint", ts: "1704099500.000100" },
      { type: "message", user: "UAUTRE", text: "Voir <https://semisto.org|le site>", ts: "1704099700.000200",
        thread_ts: "1704099600.000100" },
      { type: "message", user: "UDEMO", text: "test", ts: "1704099800.000300" }
    ]
    ecrire "life/2024-02-01.json", [ { type: "message", user: "UAUTRE", text: "Pause café", ts: "1706778000.000100",
                                      files: [ { name: "photo.jpg" } ] } ]
    ecrire "projet-barsy/2024-03-01.json", [ { type: "message", user: "UMOI", text: "Plantation jeudi", ts: "1709290800.000100" } ]
  end

  def correspondance(canaux: nil)
    {
      "canaux" => canaux || [
        { "slack_id" => "CGEN", "nom" => "general", "decision" => "existant", "projet" => "QG" },
        { "slack_id" => "CLIFE", "nom" => "life", "decision" => "existant", "projet" => "qg" },
        { "slack_id" => "CBARSY", "nom" => "projet-barsy", "decision" => "existant", "projet" => "Barsy" },
        { "slack_id" => "CFLUX", "nom" => "flux", "decision" => "ignorer", "projet" => "" }
      ],
      "personnes" => [
        { "slack_id" => "UMOI", "decision" => "associer", "email_terranova" => @moi.email_address.upcase },
        { "slack_id" => "UAUTRE", "decision" => "associer", "email_terranova" => "ancienne@semisto.test" },
        { "slack_id" => "UDEMO", "decision" => "ignorer", "email_terranova" => "demo@slack.test" }
      ]
    }
  end

  def importeur(**opts) = Legacy::SlackImporter.new(hub: @hub, export: @dir, correspondance: correspondance(**opts))

  def lignes(projet, nom) = projet.tools.find_by(kind: "campfire", name: nom).root_recording.recordable.lines.order(:created_at)

  test "un salon par canal, nommé d'après lui, dans l'ordre du temps et sans fil" do
    export!
    @barsy.install_tool!(kind: "campfire", name: nil, creator: @moi)
    imp = importeur
    assert_empty imp.problemes
    imp.importer!(a_blanc: false)

    general = lignes(@qg, "general")
    assert_equal [ "Bonjour @#{@autre.display_name} & bienvenue", "Voir le site (https://semisto.org)" ], general.map(&:body)
    assert_equal [ @moi, @autre ], general.map(&:creator), "l'alias retrouve le compte"
    assert_equal 1704099600, general.first.created_at.to_i, "la date du message Slack"
    assert_equal [ "Pause café\n📎 photo.jpg" ], lignes(@qg, "life").map(&:body)

    # Barsy n'a qu'un canal et qu'un Chat : le canal s'y verse.
    assert_equal 1, @barsy.tools.where(kind: "campfire").count
    assert_equal [ "Plantation jeudi" ], @barsy.tools.find_by(kind: "campfire").root_recording.recordable.lines.map(&:body)

    rapport = imp.rapport.index_by { |r| r[:canal] }
    assert_equal 2, rapport["#general"][:ecartes], "l'arrivée et le compte ignoré sont écartés"
  end

  test "les membres du projet sont abonnés à chaque salon importé, et l'historique est lu" do
    export!
    importeur.importer!(a_blanc: false)

    life = @qg.tools.find_by(kind: "campfire", name: "life").root_recording
    assert life.subscribed?(@moi) && life.subscribed?(@autre), "accès = membres du projet, même pour un second salon"
    assert_equal 0, Campfire.unread_line_counts_for(@moi, [ life.recordable_id ])[life.recordable_id].to_i
  end

  test "importer ne prévient personne" do
    export!
    assert_no_difference -> { Notification.count } do
      assert_no_enqueued_jobs(only: NovaReplyJob) { importeur.importer!(a_blanc: false) }
    end
  end

  test "rejouer l'import n'ajoute rien" do
    export!
    importeur.importer!(a_blanc: false)
    assert_no_difference -> { CampfireLine.count } do
      imp = importeur
      imp.importer!(a_blanc: false)
      assert_equal 0, imp.rapport.sum { |r| r[:importes] }
    end
  end

  test "à blanc, rien n'est écrit" do
    export!
    assert_no_difference [ "CampfireLine.count", "Tool.count" ] do
      imp = importeur
      imp.importer!
      assert_equal 2, imp.rapport.find { |r| r[:canal] == "#general" }[:a_importer]
    end
  end

  test "un projet, un compte ou un canal introuvable arrête tout en le nommant" do
    export!
    imp = importeur(canaux: [ { "slack_id" => "CX", "nom" => "inconnu", "decision" => "existant", "projet" => "Nulle part" } ])
    assert_includes imp.problemes, "Projet introuvable dans le hub #{@hub.name} : « Nulle part » (canal #inconnu)"
    assert_includes imp.problemes, "Canal absent de l'export : #inconnu"
    assert_raises(ArgumentError) { imp.importer!(a_blanc: false) }
    assert_equal 0, CampfireLine.where.not(import_ref: nil).count
  end

  test "l'export se lit aussi tel quel, en ZIP" do
    export!
    zip = File.join(Dir.mktmpdir, "export.zip")
    Zip::File.open(zip, create: true) do |z|
      Dir.glob("**/*", base: @dir).each { |f| z.add(f, File.join(@dir, f)) if File.file?(File.join(@dir, f)) }
    end
    imp = Legacy::SlackImporter.new(hub: @hub, export: zip, correspondance: correspondance)
    imp.importer!(a_blanc: false)
    assert_equal [ "Plantation jeudi" ], @barsy.tools.find_by(kind: "campfire").root_recording.recordable.lines.map(&:body)
  end

  test "un canal au nom accentué se retrouve dans le ZIP de Slack" do
    export!
    ecrire "gt-économique/2024-04-01.json", [ { type: "message", user: "UMOI", text: "Budget", ts: "1711962000.000100" } ]
    zip = File.join(Dir.mktmpdir, "export.zip")
    Zip::File.open(zip, create: true) do |z|
      Dir.glob("**/*", base: @dir).each { |f| z.add(f, File.join(@dir, f)) if File.file?(File.join(@dir, f)) }
    end
    canaux = correspondance["canaux"] + [ { "slack_id" => "CECO", "nom" => "gt-économique", "decision" => "existant", "projet" => "QG" } ]
    imp = Legacy::SlackImporter.new(hub: @hub, export: zip, correspondance: correspondance(canaux:))
    assert_empty imp.problemes
    imp.importer!(a_blanc: false)
    assert_equal [ "Budget" ], lignes(@qg, "gt-économique").map(&:body)
  end

  test "un ancien membre garde ses messages, sous un compte créé sans accès ni e-mail" do
    export!
    ecrire "users.json", [
      { id: "UMOI", name: "moi", profile: { email: "moi@slack.test" } },
      { id: "UAUTRE", name: "autre", profile: { email: "ancienne@semisto.test" } },
      { id: "UDEMO", name: "demo", deleted: true, real_name: "Demo User", profile: { real_name: "Demo User", email: "Demo@Semisto.test" } }
    ]
    table = correspondance
    table["personnes"].find { |p| p["slack_id"] == "UDEMO" }.merge!("decision" => "ancien", "email_terranova" => "")

    imp = Legacy::SlackImporter.new(hub: @hub, export: @dir, correspondance: table)
    assert_empty imp.problemes
    assert_no_difference "User.count" do
      imp.importer!
      assert_equal [ "demo@semisto.test" ], imp.comptes_crees
    end

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      Legacy::SlackImporter.new(hub: @hub, export: @dir, correspondance: table).importer!(a_blanc: false)
    end
    demo = User.find_by!(email_address: "demo@semisto.test")
    assert_equal "Demo User", demo.full_name
    assert_not demo.memberships.exists?, "aucun accès à un hub"
    assert_equal [ @moi, @autre, demo ], lignes(@qg, "general").map(&:creator)

    # Rejouer retrouve le compte au lieu d'en créer un second.
    imp = Legacy::SlackImporter.new(hub: @hub, export: @dir, correspondance: table)
    assert_no_difference("User.count") { imp.importer!(a_blanc: false) }
    assert_empty imp.comptes_crees
  end

  test "le projet se retrouve sans casse, accents ni ponctuation, et « QG » désigne le QG du hub" do
    export!
    @qg.update!(name: "Ancien nom")
    hq = Project.create!(hub: @hub, name: "HQ", kind: "hq", creator: @moi)
    jardins = projet("Jardins d'Ici – Étape 1")
    table = correspondance(canaux: [
      { "slack_id" => "CGEN", "nom" => "general", "decision" => "existant", "projet" => "QG" },
      { "slack_id" => "CBARSY", "nom" => "projet-barsy", "decision" => "existant", "projet" => "jardins d ici etape 1" }
    ])
    imp = Legacy::SlackImporter.new(hub: @hub, export: @dir, correspondance: table)
    assert_empty imp.problemes
    assert_equal [ hq.name, jardins.name ], imp.send(:canaux).map { |c| imp.send(:projet_pour, c).name }
  end

  test "un projet introuvable propose les noms proches" do
    export!
    projet("Domaine de l'ULB")
    imp = importeur(canaux: [ { "slack_id" => "CBARSY", "nom" => "projet-barsy", "decision" => "existant", "projet" => "Le Domaine Ulb" } ])
    assert_equal [ "Projet introuvable dans le hub #{@hub.name} : « Le Domaine Ulb » (canal #projet-barsy) — proches : « Domaine de l'ULB »" ], imp.problemes
  end

  test "les émojis de Slack arrivent en émojis, et la tâche convertit les lignes déjà importées" do
    export!
    ecrire "projet-barsy/2024-03-01.json", [ { type: "message", user: "UMOI", text: "Merci :wink:", ts: "1709290800.000100" } ]
    importeur.importer!(a_blanc: false)
    ligne = CampfireLine.find_by!(import_ref: "slack:CBARSY:1709290800.000100")
    assert_equal "Merci 😉", ligne.body

    ligne.update_column(:body, "Bravo :+1::+1:")
    Rails.application.load_tasks unless Rake::Task.task_defined?("slack:emojis")
    with_env("CONFIRM" => "oui-convertir") { capture_io { Rake::Task["slack:emojis"].execute } }
    assert_equal "Bravo 👍👍", ligne.reload.body
  end

  # Les fichiers : l'export n'en porte que l'adresse signée ; le rapatriement
  # les télécharge et les joint aux lignes déjà importées.
  def export_avec_fichiers!
    export!
    ecrire "life/2024-02-01.json", [
      { type: "message", user: "UAUTRE", text: "Pause café", ts: "1706778000.000100",
        files: [ { name: "photo.jpg", mimetype: "image/jpeg", url_private_download: "https://files.slack.com/photo.jpg?t=xoxe-1" },
                 { name: "plan.pdf", mimetype: "application/pdf", url_private_download: "https://files.slack.com/plan.pdf?t=xoxe-1" },
                 { name: "vieux.png", mode: "hidden_by_limit" } ] }
    ]
  end

  def faux_slack(appels = [])
    ->(url) { appels << url; [ StringIO.new("contenu de #{url}"), "application/octet-stream" ] }
  end

  test "les fichiers joints sont rapatriés sur les lignes importées, sans prévenir personne" do
    export_avec_fichiers!
    importeur.importer!(a_blanc: false)
    ligne = CampfireLine.find_by!(import_ref: "slack:CLIFE:1706778000.000100")
    assert_equal "Pause café\n📎 photo.jpg\n📎 plan.pdf\n📎 vieux.png", ligne.body
    avant = ligne.updated_at

    bilan = nil
    assert_no_difference -> { Notification.count } do
      assert_no_enqueued_jobs(only: NovaReplyJob) { bilan = importeur.rapatrier_fichiers!(a_blanc: false, telecharger: faux_slack) }
    end
    assert_equal 2, bilan[:rapatries]
    assert_equal 1, bilan[:indisponibles]
    assert_empty bilan[:echecs]

    ligne.reload
    assert_equal "photo.jpg", ligne.attachment.filename.to_s
    assert_equal "image/jpeg", ligne.attachment.content_type
    assert_equal "Pause café\n📎 vieux.png", ligne.body, "le nom d'un fichier perdu reste, celui d'un rapatrié s'en va"
    assert_equal avant, ligne.updated_at

    soeur = CampfireLine.find_by!(import_ref: "slack:CLIFE:1706778000.000100:1")
    assert_equal "plan.pdf", soeur.attachment.filename.to_s
    assert_equal [ ligne.campfire_id, ligne.creator_id ], [ soeur.campfire_id, soeur.creator_id ]
    assert_operator soeur.created_at, :>, ligne.created_at
  end

  test "rejouer le rapatriement ne retélécharge rien ; à blanc, un seul essai et rien d'écrit" do
    export_avec_fichiers!
    importeur.importer!(a_blanc: false)

    appels = []
    assert_no_difference [ "ActiveStorage::Attachment.count", "CampfireLine.count" ] do
      bilan = importeur.rapatrier_fichiers!(a_blanc: true, telecharger: faux_slack(appels))
      assert_match(/\AOK/, bilan[:essai])
    end
    assert_equal 1, appels.size

    importeur.rapatrier_fichiers!(a_blanc: false, telecharger: faux_slack)
    appels = []
    bilan = importeur.rapatrier_fichiers!(a_blanc: false, telecharger: faux_slack(appels))
    assert_empty appels
    assert_equal 2, bilan[:deja_la]
  end

  test "un téléchargement refusé est nommé, et la ligne garde le nom du fichier" do
    export_avec_fichiers!
    importeur.importer!(a_blanc: false)
    bilan = importeur.rapatrier_fichiers!(a_blanc: false, telecharger: ->(_) { raise "HTTP 403" })
    assert_equal [ "#life · photo.jpg : HTTP 403", "#life · plan.pdf : HTTP 403" ], bilan[:echecs]
    assert_includes CampfireLine.find_by!(import_ref: "slack:CLIFE:1706778000.000100").body, "📎 photo.jpg"
    assert_nil CampfireLine.find_by(import_ref: "slack:CLIFE:1706778000.000100:1")
  end

  def with_env(vars)
    anciennes = vars.keys.to_h { |k| [ k, ENV[k] ] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    anciennes.each { |k, v| ENV[k] = v }
  end
end
