require "test_helper"

# v2, « Tout » > Commentaires et Fichiers, à parité de la v1 (suite de #319) :
# - un commentaire sort EN ENTIER (corps, nature, boosts et leur retrait, droits
#   du menu), le même dessin que le fil d'une page ;
# - une réponse entrante porte ses pièces jointes ;
# - un fichier sort avec sa vignette, son aperçu (image ou PDF), son
#   téléchargement et sa légende ; un document, un lien, leur genre ;
# - rien d'un autre hub, jamais, avec de vrais enregistrements de l'autre hub.
class ApiMyEverythingParityTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    sign_in_as @me
    post switch_hub_path(@hub)
    @projet = projet("Verger des Sources")
  end

  def projet(name, hub: @hub)
    Current.set(user: @other_one, hub: hub) do
      Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: "all_access").tap do |p|
        [ @other_one, @me ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      end
    end
  end

  def outil(project, kind) = Current.set(user: @other_one, hub: project.hub) { project.install_tool!(kind: kind, creator: @other_one).root_recording }

  def element(project, parent, recordable, title, par: @me)
    Current.set(user: par, hub: project.hub) do
      Recording.compose!(bucket: project, creator: par, parent: parent, recordable: recordable, title: title)
    end
  end

  def screen(key)
    get "/api/v1/my/everything/#{key}"
    assert_response :success
    JSON.parse(response.body)["everything_screen"]
  end

  def project_message
    element(@projet, outil(@projet, "message_board"), Message.new(body: "<p>Samedi</p>"), "Plantation")
  end

  test "un commentaire sort en entier : corps, nature, boosts, droits du menu, et le hub qui sert aux gestes" do
    message = project_message
    at_me = element(@projet, message, Comment.new(body: "<p>J'apporte les <strong>bêches</strong>.</p>"), nil)
    one_other = element(@projet, message, Comment.new(body: "<p>Moi, les gants.</p>"), nil, par: @other_one)

    e = screen("comments")
    assert_equal @hub.id, e["hub_id"]
    mine = e["items"].find { |i| i["id"] == at_me.id }["commentaire"]
    assert_includes mine["body_html"], "<strong>bêches</strong>"
    assert_equal "internal", mine["nature"]
    assert_equal true, mine["can_edit"], "l'auteur corrige son commentaire"
    assert_equal true, mine["can_trash"]
    assert_equal true, mine["can_boost"]
    assert_equal [], mine["pieces"]
    assert_equal @me.display_name, mine.dig("auteur", "name")

    other = e["items"].find { |i| i["id"] == one_other.id }["commentaire"]
    assert_equal false, other["can_edit"], "on ne corrige pas le commentaire d'un autre"
    assert_equal true, other["can_boost"], "mais on y réagit"
  end

  test "mes boosts sur un commentaire sont retirables, ceux des autres non" do
    message = project_message
    comment = element(@projet, message, Comment.new(body: "<p>Bravo</p>"), nil, par: @other_one)
    Boost.create!(boostable: comment, booster: @me, content: "🎉")
    Boost.create!(boostable: comment, booster: @other_one, content: "👍")

    boosts = screen("comments")["items"].find { |i| i["id"] == comment.id }.dig("commentaire", "boosts")
    assert_equal({ "🎉" => true, "👍" => false }, boosts.to_h { |b| [ b["content"], b["mine"] ] })
  end

  test "une réponse entrante dit sa nature, son expéditeur et ses pièces jointes" do
    box = outil(@projet, "inbox")
    transfer = element(@projet, box, InboxForward.new(from_email: "client@exemple.org", subject: "Devis"), "Devis")
    incoming = Comment.new(body: "<p>Merci, c'est reçu.</p>", kind: "inbound", from_email: "client@exemple.org")
    incoming.attachments.attach(io: StringIO.new("octets"), filename: "bon-de-commande.pdf", content_type: "application/pdf")
    row = element(@projet, transfer, incoming, nil)

    c = screen("comments")["items"].find { |i| i["id"] == row.id }["commentaire"]
    assert_equal "inbound", c["nature"]
    assert_equal "client@exemple.org", c.dig("auteur", "name")
    assert_nil c.dig("auteur", "id")
    assert_equal [ "bon-de-commande.pdf" ], c["pieces"].map { |p| p["nom"] }
    assert_match %r{\A/rails/active_storage/blobs/}, c["pieces"].first["url"]
  end

  test "un fichier image : vignette, aperçu en place, téléchargement et légende" do
    vault = outil(@projet, "vault")
    upload = Upload.new(caption: "Plan de la haie")
    upload.file.attach(io: File.open(file_fixture("facture.png")), filename: "plan.png", content_type: "image/png")
    row = element(@projet, vault, upload, "Plan de la haie.png")

    f = screen("files")["items"].find { |i| i["id"] == row.id }["fichier"]
    assert_equal "upload", f["genre"]
    assert_equal "image", f["apercu"]
    assert_equal "Plan de la haie", f["legende"]
    assert_equal true, f["peut_ecrire"]
    assert_match %r{disposition=inline|/plan\.png}, f["url_apercu"]
    assert_match %r{/plan\.png}, f["url_telechargement"]
    assert_not_equal f["url_apercu"], f["url_telechargement"]
  end

  test "un PDF a un aperçu, un fichier quelconque n'en a pas" do
    vault = outil(@projet, "vault")
    pdf = Upload.new
    pdf.file.attach(io: File.open(file_fixture("document.pdf")), filename: "cahier.pdf", content_type: "application/pdf")
    docx = Upload.new
    docx.file.attach(io: StringIO.new("x"), filename: "notes.docx", content_type: "application/vnd.openxmlformats-officedocument.wordprocessingml.document", identify: false)
    a = element(@projet, vault, pdf, "cahier.pdf")
    b = element(@projet, vault, docx, "notes.docx")

    items = screen("files")["items"]
    assert_equal "pdf", items.find { |i| i["id"] == a.id }.dig("fichier", "apercu")
    without = items.find { |i| i["id"] == b.id }["fichier"]
    assert_nil without["apercu"]
    assert_nil without["url_apercu"]
    assert without["url_telechargement"].present?, "le téléchargement reste offert"
  end

  test "un document et un lien disent leur genre ; la couleur n'est offerte à aucun des trois" do
    vault = outil(@projet, "vault")
    doc = element(@projet, vault, Document.new(body: "<p>Notes</p>"), "Notes de plantation")
    link = element(@projet, vault, CloudLink.new(url: "https://drive.exemple.org/x", service: "other"), "Tableur")

    items = screen("files")["items"]
    assert_equal "document", items.find { |i| i["id"] == doc.id }.dig("fichier", "genre")
    l = items.find { |i| i["id"] == link.id }["fichier"]
    assert_equal "lien", l["genre"]
    assert_equal "https://drive.exemple.org/x", l["adresse"]
    [ Document, Upload, CloudLink ].each { |k| assert_not k.new.respond_to?(:color), "#{k} n'a pas de couleur : le menu de la v1 ne la proposait pas non plus" }
  end

  test "rien d'un autre hub : ni commentaire ni fichier, même avec de vrais enregistrements là-bas" do
    elsewhere = projet("Ailleurs", hub: hubs(:catalunya))
    message = element(elsewhere, outil(elsewhere, "message_board"), Message.new(body: "<p>Hola</p>"), "Reunión")
    element(elsewhere, message, Comment.new(body: "<p>Secreto</p>"), nil)
    upload = Upload.new
    upload.file.attach(io: StringIO.new("x"), filename: "secreto.pdf", content_type: "application/pdf")
    element(elsewhere, outil(elsewhere, "vault"), upload, "secreto.pdf")

    assert_not_includes response_text("comments"), "Secreto"
    assert_not_includes response_text("files"), "secreto"
  end

  # Les droits d'écriture se lisent projet par projet, dans la MÊME réponse. Aujourd'hui
  # `Recording.visible_to` et `Project#writable_by?` s'adossent tous deux à `accessible_to` :
  # un projet que « Tout » montre est écrivable. Le jour où l'ouverture en lecture
  # (`readable_in_hub`) entrera dans « Tout », un projet lu mais non écrit y paraîtra : la
  # garde d'écriture est donc posée ici sur UN projet, sans toucher à ce qu'il montre.
  module ReadOnlyByProject
    def writable_by?(user) = ApiMyEverythingParityTest.lecture_seule.include?(id) ? false : super
  end
  Project.prepend(ReadOnlyByProject)

  def self.lecture_seule = (@read_only ||= Set.new)
  teardown { self.class.lecture_seule.clear }

  test "les droits d'écriture se lisent projet par projet : un projet lu seulement ne donne ni réaction, ni correction, ni corbeille, ni menu, à côté d'un projet écrit" do
    read = projet("Verger voisin")

    message = project_message
    written = element(@projet, message, Comment.new(body: "<p>Écrit</p>"), nil)
    read_message = element(read, outil(read, "message_board"), Message.new(body: "<p>Lu</p>"), "Voisin")
    single = element(read, read_message, Comment.new(body: "<p>Lu seulement</p>"), nil)
    doc_written = element(@projet, outil(@projet, "vault"), Document.new(body: "<p>A</p>"), "Doc écrit")
    doc_read = element(read, outil(read, "vault"), Document.new(body: "<p>B</p>"), "Doc lu")

    # Posé APRÈS la création : la garde d'écriture du modèle refuserait de la bâtir.
    self.class.lecture_seule << read.id

    items = screen("comments")["items"]
    first = items.find { |i| i["id"] == written.id }["commentaire"]
    second = items.find { |i| i["id"] == single.id }["commentaire"]
    assert_equal [ true, true, true ], first.values_at("can_boost", "can_edit", "can_trash")
    assert_equal [ false, false, false ], second.values_at("can_boost", "can_edit", "can_trash"), "un projet lu seulement n'ouvre aucun geste, même sur mon propre commentaire"

    files = screen("files")["items"]
    assert_equal true, files.find { |i| i["id"] == doc_written.id }.dig("fichier", "peut_ecrire")
    assert_equal false, files.find { |i| i["id"] == doc_read.id }.dig("fichier", "peut_ecrire")
  end

  def response_text(key)
    get "/api/v1/my/everything/#{key}"
    response.body
  end
end
