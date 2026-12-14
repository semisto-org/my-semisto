require "test_helper"

# v2, « Tout » > Commentaires et Fichiers, à parité de la v1 (suite de #319) :
# - un commentaire sort EN ENTIER (corps, nature, boosts et leur retrait, droits
#   du menu), le même dessin que le fil d'une page ;
# - une réponse entrante porte ses pièces jointes ;
# - un fichier sort avec sa vignette, son aperçu (image ou PDF), son
#   téléchargement et sa légende ; un document, un lien, leur genre ;
# - rien d'un autre hub, jamais, avec de vrais enregistrements de l'autre hub.
class ApiMyEverythingPariteTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    sign_in_as @moi
    post switch_hub_path(@hub)
    @projet = projet("Verger des Sources")
  end

  def projet(nom, hub: @hub)
    Current.set(user: @autre, hub: hub) do
      Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: "all_access").tap do |p|
        [ @autre, @moi ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      end
    end
  end

  def outil(projet, kind) = Current.set(user: @autre, hub: projet.hub) { projet.install_tool!(kind: kind, creator: @autre).root_recording }

  def element(projet, parent, recordable, titre, par: @moi)
    Current.set(user: par, hub: projet.hub) do
      Recording.compose!(bucket: projet, creator: par, parent: parent, recordable: recordable, title: titre)
    end
  end

  def ecran(cle)
    get "/api/v1/my/everything/#{cle}"
    assert_response :success
    JSON.parse(response.body)["everything_screen"]
  end

  def message_du_projet
    element(@projet, outil(@projet, "message_board"), Message.new(body: "<p>Samedi</p>"), "Plantation")
  end

  test "un commentaire sort en entier : corps, nature, boosts, droits du menu, et le hub qui sert aux gestes" do
    message = message_du_projet
    a_moi = element(@projet, message, Comment.new(body: "<p>J'apporte les <strong>bêches</strong>.</p>"), nil)
    d_un_autre = element(@projet, message, Comment.new(body: "<p>Moi, les gants.</p>"), nil, par: @autre)

    e = ecran("comments")
    assert_equal @hub.id, e["hub_id"]
    mien = e["items"].find { |i| i["id"] == a_moi.id }["commentaire"]
    assert_includes mien["body_html"], "<strong>bêches</strong>"
    assert_equal "internal", mien["nature"]
    assert_equal true, mien["can_edit"], "l'auteur corrige son commentaire"
    assert_equal true, mien["can_trash"]
    assert_equal true, mien["can_boost"]
    assert_equal [], mien["pieces"]
    assert_equal @moi.display_name, mien.dig("auteur", "name")

    autre = e["items"].find { |i| i["id"] == d_un_autre.id }["commentaire"]
    assert_equal false, autre["can_edit"], "on ne corrige pas le commentaire d'un autre"
    assert_equal true, autre["can_boost"], "mais on y réagit"
  end

  test "mes boosts sur un commentaire sont retirables, ceux des autres non" do
    message = message_du_projet
    commentaire = element(@projet, message, Comment.new(body: "<p>Bravo</p>"), nil, par: @autre)
    Boost.create!(boostable: commentaire, booster: @moi, content: "🎉")
    Boost.create!(boostable: commentaire, booster: @autre, content: "👍")

    boosts = ecran("comments")["items"].find { |i| i["id"] == commentaire.id }.dig("commentaire", "boosts")
    assert_equal({ "🎉" => true, "👍" => false }, boosts.to_h { |b| [ b["content"], b["mine"] ] })
  end

  test "une réponse entrante dit sa nature, son expéditeur et ses pièces jointes" do
    boite = outil(@projet, "inbox")
    transfert = element(@projet, boite, InboxForward.new(from_email: "client@exemple.org", subject: "Devis"), "Devis")
    entrant = Comment.new(body: "<p>Merci, c'est reçu.</p>", kind: "inbound", from_email: "client@exemple.org")
    entrant.attachments.attach(io: StringIO.new("octets"), filename: "bon-de-commande.pdf", content_type: "application/pdf")
    ligne = element(@projet, transfert, entrant, nil)

    c = ecran("comments")["items"].find { |i| i["id"] == ligne.id }["commentaire"]
    assert_equal "inbound", c["nature"]
    assert_equal "client@exemple.org", c.dig("auteur", "name")
    assert_nil c.dig("auteur", "id")
    assert_equal [ "bon-de-commande.pdf" ], c["pieces"].map { |p| p["nom"] }
    assert_match %r{\A/rails/active_storage/blobs/}, c["pieces"].first["url"]
  end

  test "un fichier image : vignette, aperçu en place, téléchargement et légende" do
    coffre = outil(@projet, "vault")
    upload = Upload.new(caption: "Plan de la haie")
    upload.file.attach(io: File.open(file_fixture("facture.png")), filename: "plan.png", content_type: "image/png")
    ligne = element(@projet, coffre, upload, "Plan de la haie.png")

    f = ecran("files")["items"].find { |i| i["id"] == ligne.id }["fichier"]
    assert_equal "upload", f["genre"]
    assert_equal "image", f["apercu"]
    assert_equal "Plan de la haie", f["legende"]
    assert_equal true, f["peut_ecrire"]
    assert_match %r{disposition=inline|/plan\.png}, f["url_apercu"]
    assert_match %r{/plan\.png}, f["url_telechargement"]
    assert_not_equal f["url_apercu"], f["url_telechargement"]
  end

  test "un PDF a un aperçu, un fichier quelconque n'en a pas" do
    coffre = outil(@projet, "vault")
    pdf = Upload.new
    pdf.file.attach(io: File.open(file_fixture("document.pdf")), filename: "cahier.pdf", content_type: "application/pdf")
    docx = Upload.new
    docx.file.attach(io: StringIO.new("x"), filename: "notes.docx", content_type: "application/vnd.openxmlformats-officedocument.wordprocessingml.document", identify: false)
    a = element(@projet, coffre, pdf, "cahier.pdf")
    b = element(@projet, coffre, docx, "notes.docx")

    items = ecran("files")["items"]
    assert_equal "pdf", items.find { |i| i["id"] == a.id }.dig("fichier", "apercu")
    sans = items.find { |i| i["id"] == b.id }["fichier"]
    assert_nil sans["apercu"]
    assert_nil sans["url_apercu"]
    assert sans["url_telechargement"].present?, "le téléchargement reste offert"
  end

  test "un document et un lien disent leur genre ; la couleur n'est offerte à aucun des trois" do
    coffre = outil(@projet, "vault")
    doc = element(@projet, coffre, Document.new(body: "<p>Notes</p>"), "Notes de plantation")
    lien = element(@projet, coffre, CloudLink.new(url: "https://drive.exemple.org/x", service: "other"), "Tableur")

    items = ecran("files")["items"]
    assert_equal "document", items.find { |i| i["id"] == doc.id }.dig("fichier", "genre")
    l = items.find { |i| i["id"] == lien.id }["fichier"]
    assert_equal "lien", l["genre"]
    assert_equal "https://drive.exemple.org/x", l["adresse"]
    [ Document, Upload, CloudLink ].each { |k| assert_not k.new.respond_to?(:color), "#{k} n'a pas de couleur : le menu de la v1 ne la proposait pas non plus" }
  end

  test "rien d'un autre hub : ni commentaire ni fichier, même avec de vrais enregistrements là-bas" do
    ailleurs = projet("Ailleurs", hub: hubs(:catalunya))
    message = element(ailleurs, outil(ailleurs, "message_board"), Message.new(body: "<p>Hola</p>"), "Reunión")
    element(ailleurs, message, Comment.new(body: "<p>Secreto</p>"), nil)
    upload = Upload.new
    upload.file.attach(io: StringIO.new("x"), filename: "secreto.pdf", content_type: "application/pdf")
    element(ailleurs, outil(ailleurs, "vault"), upload, "secreto.pdf")

    assert_not_includes response_texte("comments"), "Secreto"
    assert_not_includes response_texte("files"), "secreto"
  end

  # Les droits d'écriture se lisent projet par projet, dans la MÊME réponse. Aujourd'hui
  # `Recording.visible_to` et `Project#writable_by?` s'adossent tous deux à `accessible_to` :
  # un projet que « Tout » montre est écrivable. Le jour où l'ouverture en lecture
  # (`readable_in_hub`) entrera dans « Tout », un projet lu mais non écrit y paraîtra : la
  # garde d'écriture est donc posée ici sur UN projet, sans toucher à ce qu'il montre.
  module LectureSeuleParProjet
    def writable_by?(user) = ApiMyEverythingPariteTest.lecture_seule.include?(id) ? false : super
  end
  Project.prepend(LectureSeuleParProjet)

  def self.lecture_seule = (@lecture_seule ||= Set.new)
  teardown { self.class.lecture_seule.clear }

  test "les droits d'écriture se lisent projet par projet : un projet lu seulement ne donne ni réaction, ni correction, ni corbeille, ni menu, à côté d'un projet écrit" do
    lu = projet("Verger voisin")

    message = message_du_projet
    ecrit = element(@projet, message, Comment.new(body: "<p>Écrit</p>"), nil)
    message_lu = element(lu, outil(lu, "message_board"), Message.new(body: "<p>Lu</p>"), "Voisin")
    seul = element(lu, message_lu, Comment.new(body: "<p>Lu seulement</p>"), nil)
    doc_ecrit = element(@projet, outil(@projet, "vault"), Document.new(body: "<p>A</p>"), "Doc écrit")
    doc_lu = element(lu, outil(lu, "vault"), Document.new(body: "<p>B</p>"), "Doc lu")

    # Posé APRÈS la création : la garde d'écriture du modèle refuserait de la bâtir.
    self.class.lecture_seule << lu.id

    items = ecran("comments")["items"]
    premier = items.find { |i| i["id"] == ecrit.id }["commentaire"]
    second = items.find { |i| i["id"] == seul.id }["commentaire"]
    assert_equal [ true, true, true ], premier.values_at("can_boost", "can_edit", "can_trash")
    assert_equal [ false, false, false ], second.values_at("can_boost", "can_edit", "can_trash"), "un projet lu seulement n'ouvre aucun geste, même sur mon propre commentaire"

    fichiers = ecran("files")["items"]
    assert_equal true, fichiers.find { |i| i["id"] == doc_ecrit.id }.dig("fichier", "peut_ecrire")
    assert_equal false, fichiers.find { |i| i["id"] == doc_lu.id }.dig("fichier", "peut_ecrire")
  end

  def response_texte(cle)
    get "/api/v1/my/everything/#{cle}"
    response.body
  end
end
