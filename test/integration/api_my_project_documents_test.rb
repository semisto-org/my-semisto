require "test_helper"

# v2, les documents d'un coffre « Docs & fichiers » :
#   GET   /api/v1/my/projects/:project_id/documents/new   (le composeur)
#   POST  /api/v1/my/projects/:project_id/documents       (publier, brouillon, programmer)
#   GET   /api/v1/my/projects/:project_id/documents/:id   (la page)
#   PATCH /api/v1/my/projects/:project_id/documents/:id   (modifier)
# Ce que ce banc gèle :
# - la page lit le corps rendu et assaini, l'historique, le fil, et `edit`
#   pour qui écrit dans le projet (un document se corrige à plusieurs) ;
# - un document doit vivre sous un coffre visible du projet, hors corbeille,
#   dans un dossier du projet : sinon 404 ;
# - publier passe par `Document.post!` (« qui est prévenu ») ; le brouillon et
#   la programmation retiennent le dossier ; une date passée est refusée ;
# - modifier garde la version d'avant ; les fichiers joints se gardent, se
#   joignent (envoi direct, 422 invalid_signed_id si ce n'est pas le mien) et
#   se retirent ;
# - un lecteur est refusé en 403 read_only_project ; un hub étranger, 404.
class ApiMyProjectDocumentsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @me
  end

  def projet(name, membres: [ @me ], hub: @hub)
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      ([ @other_one ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @vault = p.install_tool!(kind: "vault", creator: @other_one).root_recording
      p
    end
  end

  def dossier(project, title, parent: @vault)
    Current.set(user: @other_one, hub: project.hub) do
      Recording.compose!(bucket: project, creator: @other_one, parent: parent, recordable: Vault.new, title: title)
    end
  end

  def document(project, title, corps: "<p>Le plan de plantation.</p>", parent: @vault)
    Current.set(user: @other_one, hub: project.hub) do
      Document.post!(parent, creator: @other_one, title: title, body: corps, notify: "none")
    end
  end

  def base(p) = "/api/v1/my/projects/#{p.id}/documents"

  def erreur = JSON.parse(response.body).dig("error", "code")

  def read(p, d)
    get "#{base(p)}/#{d.id}"
    assert_response :success
    JSON.parse(response.body)["project_document"]
  end

  test "la page : corps assaini, dossier, historique, fil et edit pour qui écrit" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    d = document(p, "Plan du verger", parent: plans,
                                      corps: %(<p>Voir <a href="https://exemple.org/plan">le plan</a></p><script>alert(1)</script>))
    Current.set(user: @other_one, hub: @hub) do
      d.recordable.revised!(author: @other_one, title: nil, body: "<p>Version deux.</p>")
      Recording.compose!(bucket: p, creator: @other_one, parent: d, recordable: Comment.new(body: "<p>Merci</p>"))
    end

    page = read(p, d)
    assert page.dig("projet", "writable")
    assert_equal({ "id" => plans.id, "title" => "Plans" }, page["dossier"])
    assert_equal "Plan du verger", page.dig("document", "title")
    assert_includes page.dig("document", "body_html"), "Version deux."
    assert_equal 1, page["versions"].size
    assert_includes page["versions"].first["body_html"], %(<a href="https://exemple.org/plan">le plan</a>)
    assert_not_includes page["versions"].first["body_html"], "<script"
    assert_equal 1, page["commentaires"].size
    assert page["abonnes"].any? { _1["id"] == @other_one.id }
    assert page.dig("edit", "body_editable")
    assert_includes page.dig("edit", "body_source_html"), "Version deux."
  end

  test "hors d'un coffre visible, à la corbeille ou dans un dossier à la corbeille : 404" do
    p = projet("Verger")
    discarded = document(p, "Jeté")
    Current.set(user: @other_one, hub: @hub) { discarded.trash! }
    get "#{base(p)}/#{discarded.id}"
    assert_response :not_found

    under = dossier(p, "Archives")
    cache = document(p, "Caché", parent: under)
    Current.set(user: @other_one, hub: @hub) { under.trash! }
    get "#{base(p)}/#{cache.id}"
    assert_response :not_found

    other = projet("Ailleurs", membres: [ @me ])
    d = document(other, "Pas d'ici")
    get "#{base(p)}/#{d.id}"
    assert_response :not_found
  end

  test "le composeur : dossier choisi, abonnés sans moi, personnes à choisir" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    get "#{base(p)}/new"
    assert_response :success
    c = JSON.parse(response.body)["document_composer"]
    assert_equal @vault.id, c.dig("vault", "id")
    assert_equal [ @other_one.id ], c["subscribers"].map { _1["id"] }
    assert_not_includes c["people"].map { _1["id"] }, @me.id

    get "#{base(p)}/new", params: { vault_id: plans.id }
    assert_equal plans.id, JSON.parse(response.body).dig("document_composer", "vault", "id")

    elsewhere = projet("Ailleurs")
    get "#{base(p)}/new", params: { vault_id: elsewhere.tools.find_by(kind: "vault").root_recording.id }
    assert_response :not_found
  end

  test "le composeur : qui a coupé ses notifications n'est pas prévenu, ni Nova, ni moi (le bloc « qui est prévenu »)" do
    p = projet("Verger")
    silence = User.create!(email_address: "silence@exemple.org", password: "password", full_name: "Silence Exemple")
    Membership.find_or_create_by!(user: silence, hub: @hub) { |m| m.role = "member" }
    p.project_memberships.create!(user: silence, notify: false)
    assert_includes p.members, User.nova, "Nova est bien membre du projet"

    get "#{base(p)}/new"
    assert_response :success
    c = JSON.parse(response.body)["document_composer"]
    assert_equal [ @other_one.id ], c["subscribers"].map { _1["id"] }
    assert_not_includes c["subscribers"].map { _1["id"] }, silence.id
    assert_not_includes c["subscribers"].map { _1["id"] }, User.nova.id
  end

  test "publier : dans le dossier, seules les personnes choisies sont prévenues" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    assert_difference -> { Notification.where(kind: "document").count }, 1 do
      post base(p), params: { vault_id: plans.id, title: "Compte rendu", body: "<p>Samedi, <strong>9 h</strong>.</p>",
                              notify: "selected", notify_user_ids: [ @other_one.id ] }, headers: ORIGIN, as: :json
    end
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("document", "id"))
    assert_equal [ "Compte rendu", plans.id ], [ r.title, r.parent_id ]
    assert_includes r.recordable.body.to_s, "<strong>9 h</strong>"
    assert_equal @other_one, Notification.where(kind: "document").last.recipient

    post base(p), params: { title: " ", body: "<p>x</p>" }, headers: ORIGIN, as: :json
    assert_equal "title_required", erreur
  end

  test "brouillon et programmation : le dossier est retenu, une date passée est refusée" do
    p = projet("Verger")
    post base(p), params: { commit_action: "draft", title: "À relire", body: "<p>Premier jet</p>" }, headers: ORIGIN, as: :json
    assert_response :created
    d = @me.drafts.order(:id).last
    assert_equal [ "document", @vault.id, nil ], [ d.kind, d.vault_recording_id, d.publish_at ]

    post base(p), params: { commit_action: "draft", title: "Vide", body: "<p> </p>" }, headers: ORIGIN, as: :json
    assert_equal "body_required", erreur

    assert_no_difference -> { @me.drafts.count } do
      post base(p), params: { commit_action: "schedule", title: "Trop tard", body: "<p>x</p>",
                              publish_at: 1.hour.ago.in_time_zone(@hub.timezone).strftime("%Y-%m-%dT%H:%M") }, headers: ORIGIN, as: :json
    end
    assert_equal "publish_at_past", erreur
    post base(p), params: { commit_action: "schedule", title: "Plus tard", body: "<p>x</p>" }, headers: ORIGIN, as: :json
    assert_equal "publish_at_required", erreur

    post base(p), params: { commit_action: "schedule", title: "Plus tard", body: "<p>Demain</p>", publish_at: "2030-01-15T09:30" },
                  headers: ORIGIN, as: :json
    assert_response :created
    assert_equal Time.find_zone(@hub.timezone).parse("2030-01-15 09:30"), @me.drafts.order(:id).last.publish_at
    assert_equal 0, Recording.where(bucket: p, recordable_type: "Document").count
  end

  test "modifier : un autre membre corrige, la version d'avant est gardée" do
    p = projet("Verger")
    d = document(p, "Plan")
    patch "#{base(p)}/#{d.id}", params: { title: "Plan corrigé", body: "<p>Nouvelle version.</p>" }, headers: ORIGIN, as: :json
    assert_response :success
    page = JSON.parse(response.body)["project_document"]
    assert_equal "Plan corrigé", page.dig("document", "title")
    assert_includes page.dig("document", "body_html"), "Nouvelle version."
    assert_equal 1, page["versions"].size
    assert_includes page["versions"].first["body_html"], "Le plan de plantation."

    patch "#{base(p)}/#{d.id}", params: { title: "" }, headers: ORIGIN, as: :json
    assert_equal "title_required", erreur
  end

  def envoi(user: @me, hub: @hub, octets: "carte du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: "carte.txt", byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "text/plain")
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "une pièce jointe : le corps la garde, en prend une neuve, la retire" do
    p = projet("Verger")
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    d = document(p, "Le plan", corps: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    edit = read(p, d)["edit"]
    assert edit["body_editable"]
    assert_equal 1, Nokogiri::HTML5.fragment(edit["body_source_html"]).css("action-text-attachment[sgid]").size

    patch "#{base(p)}/#{d.id}", params: { title: "Le plan du verger" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 1, d.recordable.reload.body.body.attachments.size

    patch "#{base(p)}/#{d.id}", params: { body: edit["body_source_html"] + %(<action-text-attachment signed-id="#{envoi}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal %w[plan.png carte.txt], d.recordable.reload.body.body.attachments.map { _1.attachable.filename.to_s }

    patch "#{base(p)}/#{d.id}", params: { body: "<p>Sans pièce</p>" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 0, d.recordable.reload.body.body.attachments.size

    patch "#{base(p)}/#{d.id}", params: { body: %(<action-text-attachment signed-id="#{envoi(user: @other_one)}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur
  end

  # ISC-367 (portés de `document_attachments_test`, dont la page v1 est devenue celle de l'app React) : le
  # corps rendu de la page vient du même point unique que le v1 (`active_storage/blobs/_blob`), donc ces
  # sondes gardent d'un coup tous les documents. Elles portent sur les CLASSES et les `href` : le corps passe
  # par le désinfectant d'ActionText, qui retire les `data-*`.
  def document_with_record(p, name, type, supprimer: false)
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture(name).open, filename: name, content_type: type)
    d = document(p, "Carte du bar", corps: %(<div>Voici la carte.</div><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    blob.service.delete(blob.key) if supprimer
    [ d, blob, Nokogiri::HTML5.fragment(read(p, d).dig("document", "body_html")) ]
  end

  test "un PDF joint est rendu en aperçu dans le corps de la page, et son nom mène au fichier" do
    p = projet("Verger")
    _d, blob, body = document_with_record(p, "document.pdf", "application/pdf")

    assert_equal 1, body.css("figure.attachment--preview img.attachment__pdf-page").size
    link = body.css("a.attachment__preview-link").first
    assert link.present?, "l'aperçu ouvre le PDF"
    caption = body.css("figcaption a.attachment__link").first
    assert caption.present?, "le nom du fichier doit être un lien"
    assert_equal link["href"], caption["href"]
    assert_includes caption["href"], "/rails/active_storage/blobs/"
    assert_includes caption["href"], blob.filename.to_s
    assert_includes caption.text, "document.pdf"
  end

  test "le lien d'une pièce jointe de la page est résolvable" do
    p = projet("Verger")
    _d, _blob, body = document_with_record(p, "document.pdf", "application/pdf")

    get body.css("figcaption a.attachment__link").first["href"]
    assert_response :redirect # ActiveStorage redirige vers le service de stockage
    follow_redirect!
    assert_response :success
  end

  test "une image jointe reste rendue en image, et devient cliquable ; un type non rendable reste une pastille cliquable" do
    p = projet("Verger")
    _d, blob_image, image = document_with_record(p, "avatar.png", "image/png")
    href_image = rails_blob_path(blob_image, disposition: :inline, only_path: true)
    assert_equal 1, image.css("figure.attachment--preview img.attachment__image").size
    assert_equal [ href_image ], image.css("a.attachment__preview-link").map { _1["href"] }
    assert_equal [ href_image ], image.css("figcaption a.attachment__link").map { _1["href"] }

    _d, blob_text, text = document_with_record(p, "sample.txt", "text/plain")
    href_text = rails_blob_path(blob_text, disposition: :inline, only_path: true)
    assert_equal 1, text.css("figure.attachment--file").size
    assert_equal 0, text.css("figure.attachment--file img").size
    assert_equal [ href_text ], text.css("figcaption a.attachment__link").map { _1["href"] }
  end

  test "un blob absent du disque ne casse pas la page : la pièce se dégrade, le texte autour ne bouge pas" do
    p = projet("Verger")
    _d, _blob, body = document_with_record(p, "document.pdf", "application/pdf", supprimer: true)

    assert_equal 1, body.css("figcaption .attachment__unavailable").size
    assert_equal 0, body.css("a.attachment__link").size
    assert_equal 0, body.css("figure.attachment--preview").size
    assert_includes body.text, "Voici la carte."
    assert_equal "document.pdf", body.css("figcaption .attachment__name").text.strip
  end

  test "le filtre des pièces ne se contourne pas : figure Trix, balise en majuscules, url javascript" do
    p = projet("Verger")
    d = document(p, "Le plan")
    foreign = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "secret.png", content_type: "image/png")
    sgid = foreign.attachable_sgid
    workarounds = {
      "figure data-trix-attachment" => %(<p>a</p><figure data-trix-attachment='{"sgid":"#{sgid}","contentType":"image/png"}'></figure>),
      "balise en majuscules" => %(<p>b</p><ACTION-TEXT-ATTACHMENT sgid="#{sgid}"></ACTION-TEXT-ATTACHMENT>),
      "url javascript" => %(<p>c</p><action-text-attachment url="javascript:alert(1)" content-type="image/png"></action-text-attachment>)
    }
    workarounds.each do |item, body|
      patch "#{base(p)}/#{d.id}", params: { body: body }, headers: ORIGIN, as: :json
      assert_response :success, item
      assert_equal 0, d.reload.recordable.body.body.attachments.size, "#{item} : aucune pièce attachée"
      assert_not_includes d.recordable.body.to_s, "secret.png", item
    end
  end

  test "un lecteur lit, mais ne compose, ne publie ni ne modifie : 403 read_only_project" do
    p = projet("Standard fermé", membres: [])
    d = document(p, "Compte rendu")
    page = read(p, d)
    assert_not page.dig("projet", "writable")
    assert_nil page["edit"]
    get "#{base(p)}/new"
    assert_equal "read_only_project", erreur
    post base(p), params: { title: "Intrus", body: "<p>x</p>" }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", erreur
    patch "#{base(p)}/#{d.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    assert_equal "Compte rendu", d.reload.title
  end

  test "un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    elsewhere = hubs(:catalunya)
    p = projet("Secret", hub: elsewhere, membres: [])
    d = document(p, "Confidentiel")
    memberships(:one_catalunya).delete
    get "#{base(p)}/#{d.id}"
    assert_response :not_found
    assert_not_includes response.body, "Confidentiel"

    reset!
    get "#{base(p)}/#{d.id}"
    assert_response :unauthorized
  end

  # ── La note vocale du corps (v1 `shared/_voice_recorder`) ────────────────────

  def note_vocale(name = "voice-note.webm", octets: "OggS audio", type: "audio/webm", user: @me, hub: @hub)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: type)
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "publier avec une note vocale : elle s'attache, la correction la remplace puis la retire" do
    p = projet("Verger")
    post base(p), params: { vault_id: @vault.id, title: "Parlé", body: "<p>Écoute.</p>", notify: "none", voice_note: note_vocale },
                  headers: ORIGIN, as: :json
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("document", "id"))
    assert r.recordable.voice_note.attached?
    assert_not_nil read(p, r).dig("document", "note_vocale")

    former = r.recordable.voice_note.blob.id
    patch "#{base(p)}/#{r.id}", params: { voice_note: note_vocale("autre.webm", octets: "OggS autre") }, headers: ORIGIN, as: :json
    assert_response :success
    assert_not_equal former, r.recordable.reload.voice_note.blob.id

    patch "#{base(p)}/#{r.id}", params: { title: "Parlé encore" }, headers: ORIGIN, as: :json
    assert r.recordable.reload.voice_note.attached?, "sans clé de note, elle ne bouge pas"

    blob_removed = r.recordable.reload.voice_note.blob
    # Retirer la note se fait dans la transaction de la correction : le blob se purge APRÈS elle
    # (`purge_later`), pas dedans (une transaction annulée ne détruirait pas un fichier).
    assert_enqueued_with(job: ActiveStorage::PurgeJob) do
      patch "#{base(p)}/#{r.id}", params: { remove_voice_note: true }, headers: ORIGIN, as: :json
    end
    assert_response :success
    assert_not r.recordable.reload.voice_note.attached?
    assert ActiveStorage::Blob.exists?(blob_removed.id), "le fichier n'est pas détruit dans la transaction : la file s'en charge"
    assert_nil read(p, r).dig("document", "note_vocale")
  end

  test "une note vocale refusée ne publie rien : pas un son, celle d'un autre, brouillon" do
    p = projet("Verger")
    {
      note_vocale("plan.txt", octets: "Le plan de plantation.", type: "text/plain") => "invalid_voice_note",
      note_vocale(user: @other_one) => "invalid_signed_id",
      "n-importe-quoi" => "invalid_signed_id"
    }.each do |signed_id, code|
      assert_no_difference -> { Recording.where(recordable_type: "Document").count } do
        post base(p), params: { vault_id: @vault.id, title: "Refusé", body: "<p>x</p>", voice_note: signed_id }, headers: ORIGIN, as: :json
      end
      assert_response :unprocessable_content
      assert_equal code, erreur
      assert_equal "voice_note", JSON.parse(response.body).dig("error", "field")
    end

    %w[draft schedule].each do |action|
      assert_no_difference [ -> { Draft.count }, -> { Recording.where(recordable_type: "Document").count } ] do
        post base(p), params: { vault_id: @vault.id, commit_action: action, title: "Brouillon", body: "<p>x</p>",
                                publish_at: 2.days.from_now.iso8601, voice_note: note_vocale }, headers: ORIGIN, as: :json
      end
      assert_equal "voice_note_publish_only", erreur
    end
  end

  test "des octets de PDF annoncés audio/webm et nommés .webm : refusés par le contenu, à la publication comme à la correction, sans rien écrire" do
    p = projet("Verger")
    pdf = "%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\n"
    no = -> { note_vocale("voice-note.webm", octets: pdf, type: "audio/webm") }

    assert_no_difference [ -> { Recording.where(recordable_type: "Document").count }, -> { DocumentVersion.count } ] do
      post base(p), params: { vault_id: @vault.id, title: "Faux son", body: "<p>x</p>", notify: "none", voice_note: no.call },
                    headers: ORIGIN, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "invalid_voice_note", erreur
    assert_equal "voice_note", JSON.parse(response.body).dig("error", "field")

    post base(p), params: { vault_id: @vault.id, title: "Vrai document", body: "<p>Avant.</p>", notify: "none" }, headers: ORIGIN, as: :json
    assert_response :created
    d = Recording.find(JSON.parse(response.body).dig("document", "id"))
    assert_no_difference [ -> { Recording.count }, -> { DocumentVersion.count } ] do
      patch "#{base(p)}/#{d.id}", params: { body: "<p>Après.</p>", voice_note: no.call }, headers: ORIGIN, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "invalid_voice_note", erreur
    assert_equal "voice_note", JSON.parse(response.body).dig("error", "field")
    assert_includes d.recordable.reload.body.to_s, "Avant."
    assert_not_includes d.recordable.body.to_s, "Après."
    assert_not d.recordable.voice_note.attached?
  end

  test "un lecteur ne pose pas de note vocale sur un document" do
    p = projet("Pépinière", membres: [])
    d = document(p, "Plan")
    patch "#{base(p)}/#{d.id}", params: { voice_note: note_vocale }, headers: ORIGIN, as: :json
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    assert_not d.recordable.reload.voice_note.attached?
  end
end
