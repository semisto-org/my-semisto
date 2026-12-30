require "test_helper"

# v2 : les corps riches de l'Academy gardent leurs fichiers joints dans l'éditeur
# de l'app (notes d'un type d'activité, message d'un email du workflow, notes d'un
# contact), comme un message de projet :
# - la lecture offre le corps avec ses fichiers (`…_source_html`) et dit si
#   l'éditeur sait le relire (`…_editable`) ; une pièce qui n'est pas un fichier
#   reste à la v1 ;
# - l'écriture garde le fichier renvoyé (`sgid`), en prend un neuf (`signed-id`
#   d'un envoi direct de CETTE personne pour CE hub), retire celui qui manque, et
#   n'attache jamais le fichier d'un autre ;
# - le geste est celui de la v1 : le même droit (`academio`), le même hub.
class ApiAcademyRicheTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze
  DIVISEUR = %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>).freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    @academy = @hub.tags.find_or_create_by!(name: "academy")
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    @contact.tags = [ @academy ]
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def fichier(name = "plan.png")
    ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: name, content_type: "image/png")
  end

  def balise(blob) = %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)

  # Un envoi direct comme le fait l'écran : réserver, puis poser les octets.
  def envoi(name = "carte.txt", bytes = "texte", type: "text/plain", user: @moi, hub: @hub)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: type)
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  def pieces(rich_text) = rich_text.reload.body.attachments.map { _1.attachable.filename.to_s }
  def erreur = JSON.parse(response.body).dig("error", "code")

  # ── Notes d'un type d'activité ────────────────────────────────────────────

  test "type : la fiche offre les notes avec leurs fichiers, l'écriture les garde, en ajoute et en retire" do
    @type.update!(notes: "<div>Voir #{balise(fichier)}</div>")
    get "/api/v1/my/academy/types/#{@type.id}"
    assert_response :success
    record = JSON.parse(response.body).fetch("academy_type")
    assert record["notes_editable"]
    source = Nokogiri::HTML5.fragment(record["notes_source_html"])
    assert_equal "plan.png", source.at_css("action-text-attachment")["filename"]

    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json,
          params: { notes: record["notes_source_html"] + %(<action-text-attachment signed-id="#{envoi}"></action-text-attachment>) }
    assert_response :success
    assert_equal %w[plan.png carte.txt], pieces(@type.notes)

    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { notes: "<p>Sans fichier</p>" }
    assert_response :success
    assert_equal [], pieces(@type.notes)
  end

  test "type : le fichier d'une autre personne, d'un autre hub ou un sgid étranger ne s'attache pas" do
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json,
          params: { notes: %(<p>x</p><action-text-attachment signed-id="#{envoi(user: users(:two))}"></action-text-attachment>) }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur

    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json,
          params: { notes: %(<p>x</p><action-text-attachment signed-id="#{envoi(hub: hubs(:catalunya))}"></action-text-attachment>) }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur

    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { notes: "<p>ok</p>#{balise(fichier('secret.png'))}" }
    assert_response :success
    assert_equal [], pieces(@type.notes), "un sgid qui n'est pas déjà dans ces notes est écarté sans bruit"
  end

  test "type : des notes qui portent autre chose qu'un fichier (un filet) se reprennent avec leur pièce" do
    @type.update!(notes: "<p>x</p>")
    ActionText::RichText.where(record: @type, name: "notes").update_all(body: DIVISEUR)
    get "/api/v1/my/academy/types/#{@type.id}"
    record = JSON.parse(response.body).fetch("academy_type")
    assert record["notes_editable"]
    assert_includes record["notes_source_html"], "vnd.actiontext"
  end

  test "type : des notes avec une image d'adresse relative restent en lecture" do
    @type.update!(notes: "<p>x</p>")
    ActionText::RichText.where(record: @type, name: "notes").update_all(body: %(<img src="pomme.png">))
    get "/api/v1/my/academy/types/#{@type.id}"
    record = JSON.parse(response.body).fetch("academy_type")
    assert_equal false, record["notes_editable"]
    assert_nil record["notes_source_html"]
  end

  test "type : sans le grant academio, l'écriture est refusée" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { notes: "<p>Interdit</p>" }
    assert_response :forbidden
    assert_not_includes @type.reload.notes.to_s, "Interdit"
  end

  # ── Message d'un email du workflow ────────────────────────────────────────

  test "workflow : le message d'un email garde ses fichiers, en prend un neuf, en retire un" do
    step = @type.workflow_steps.create!(title: "Infos", phase: "before", anchor: "first_day", offset_days: -7, at_time: "09:00")
    action = step.actions.create!(kind: "email", title: "Infos", subject: "On se voit", body: "<p>Le plan #{balise(fichier)}</p>", recipients: %w[participants])
    get "/api/v1/my/academy/types/#{@type.id}/workflow"
    read = JSON.parse(response.body).dig("academy_workflow", "phases").flat_map { _1["etapes"] }.flat_map { _1["actions"] }.sole
    assert read["message_editable"]
    assert_includes read["message_source_html"], "plan.png"

    write = ->(body) {
      patch "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step.id}", headers: ORIGINE, as: :json,
            params: { actions: [ { id: action.id, kind: "email", title: "Infos", subject: "On se voit", recipients: %w[participants], body: body } ] }
    }
    write.call(read["message_source_html"] + %(<action-text-attachment signed-id="#{envoi}"></action-text-attachment>))
    assert_response :success
    assert_equal %w[plan.png carte.txt], pieces(action.reload.body)

    write.call("<p>Sans fichier</p>")
    assert_response :success
    assert_equal [], pieces(action.reload.body)
  end

  test "workflow : le fichier d'une autre action ne passe pas par le sgid d'une autre" do
    step = @type.workflow_steps.create!(title: "Infos", phase: "before", anchor: "first_day", offset_days: -7, at_time: "09:00")
    neighbour = step.actions.create!(kind: "email", title: "A", subject: "A", body: "<p>A #{balise(fichier('voisin.png'))}</p>", recipients: %w[participants])
    target = step.actions.create!(kind: "email", title: "B", subject: "B", body: "<p>B</p>", recipients: %w[participants])
    patch "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step.id}", headers: ORIGINE, as: :json,
          params: { actions: [ { id: target.id, kind: "email", title: "B", subject: "B", recipients: %w[participants], body: "<p>B</p>#{balise(neighbour.body.body.attachables.first)}" } ] }
    assert_response :success
    assert_equal [], pieces(target.reload.body), "seules les pièces de CETTE action se gardent"
    assert_equal %w[voisin.png], pieces(neighbour.body)
  end

  test "workflow : la forme indexée des actions ne contourne pas la garde des pièces" do
    step = @type.workflow_steps.create!(title: "Infos", phase: "before", anchor: "first_day", offset_days: -7, at_time: "09:00")
    neighbour = step.actions.create!(kind: "email", title: "A", subject: "A", body: "<p>A #{balise(fichier('voisin.png'))}</p>", recipients: %w[participants])
    target = step.actions.create!(kind: "email", title: "B", subject: "B", body: "<p>B</p>", recipients: %w[participants])
    patch "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step.id}", headers: ORIGINE, as: :json,
          params: { actions: { "0" => { id: target.id, kind: "email", title: "B", subject: "B", recipients: %w[participants], body: "<p>B</p>#{balise(neighbour.body.body.attachables.first)}" } } }
    assert_response :success
    assert_equal [], pieces(target.reload.body), "la forme indexée suit la même garde que le tableau"
    assert_equal %w[voisin.png], pieces(neighbour.body)
  end

  # ── Notes d'un contact ────────────────────────────────────────────────────

  test "contact Academy : la fiche offre les notes avec leurs fichiers, l'écriture suit les mêmes règles" do
    @contact.update!(notes: "<div>Préfère le matin #{balise(fichier)}</div>")
    get "/api/v1/my/academy/contacts/#{@contact.id}/edit"
    assert_response :success
    f = JSON.parse(response.body).fetch("academy_contact_form")
    assert f["notes_editable"]
    assert_includes f["notes_source_html"], "plan.png"

    patch "/api/v1/my/academy/contacts/#{@contact.id}", headers: ORIGINE, as: :json,
          params: { contact: { notes: f["notes_source_html"] + %(<action-text-attachment signed-id="#{envoi}"></action-text-attachment>) } }
    assert_response :success
    assert_equal %w[plan.png carte.txt], pieces(@contact.notes)

    patch "/api/v1/my/academy/contacts/#{@contact.id}", headers: ORIGINE, as: :json,
          params: { contact: { notes: %(<p>x</p><action-text-attachment signed-id="#{envoi(user: users(:two))}"></action-text-attachment>) } }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur
    assert_equal %w[plan.png carte.txt], pieces(@contact.notes), "un refus ne touche à rien"

    patch "/api/v1/my/academy/contacts/#{@contact.id}", headers: ORIGINE, as: :json, params: { contact: { notes: "<p>Plus rien</p>" } }
    assert_response :success
    assert_equal [], pieces(@contact.notes)
  end

  test "contact : des notes avec une image d'adresse relative restent en lecture" do
    @contact.update!(notes: "<p>x</p>")
    ActionText::RichText.where(record: @contact, name: "notes").update_all(body: %(<img src="pomme.png">))
    get "/api/v1/my/academy/contacts/#{@contact.id}/edit"
    f = JSON.parse(response.body).fetch("academy_contact_form")
    assert_equal false, f["notes_editable"]
    assert_nil f["notes_source_html"]
  end

  test "contact du carnet : la fiche de modification garde aussi les fichiers des notes" do
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "contacto") { |g| g.granted_by = @moi }
    @contact.update!(notes: "<div>Notes #{balise(fichier)}</div>")
    get "/api/v1/my/contacts/#{@contact.id}/edit"
    assert_response :success
    f = JSON.parse(response.body).fetch("contacts_formulaire")
    assert f["notes_editable"]
    patch "/api/v1/my/contacts/#{@contact.id}", headers: ORIGINE, as: :json,
          params: { contact: { notes: f["notes_source_html"] + %(<action-text-attachment signed-id="#{envoi}"></action-text-attachment>) } }
    assert_response :success
    assert_equal %w[plan.png carte.txt], pieces(@contact.notes)
  end

  test "contact d'un autre hub : introuvable" do
    elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Ailleurs", last_name: "Exemple")
    patch "/api/v1/my/academy/contacts/#{elsewhere.id}", headers: ORIGINE, as: :json, params: { contact: { notes: "<p>Volé</p>" } }
    assert_response :not_found
  end

  # ── Notes d'une idée du carnet ────────────────────────────────────────────

  test "idée : le formulaire offre les notes avec leurs fichiers, l'écriture les garde, en ajoute et en retire" do
    idea = @hub.idea_notes.create!(title: "Greffe", notes: "<div>Voir #{balise(fichier)}</div>")
    get "/api/v1/my/academy/ideas/#{idea.id}"
    assert_response :success
    f = JSON.parse(response.body).dig("academy_idee", "idee")
    assert f["notes_editable"]
    assert_equal "plan.png", Nokogiri::HTML5.fragment(f["notes_source_html"]).at_css("action-text-attachment")["filename"]

    patch "/api/v1/academio/ideas/#{idea.id}", headers: ORIGINE, as: :json,
          params: { notes: f["notes_source_html"] + %(<action-text-attachment signed-id="#{envoi}"></action-text-attachment>), content: "" }
    assert_response :success
    assert_equal %w[plan.png carte.txt], pieces(idea.notes)

    patch "/api/v1/academio/ideas/#{idea.id}", headers: ORIGINE, as: :json, params: { notes: "<p>Sans fichier</p>", content: "" }
    assert_response :success
    assert_equal [], pieces(idea.notes)
  end

  test "idée : le fichier d'une autre personne ou d'un autre hub ne s'attache pas" do
    idea = @hub.idea_notes.create!(title: "Greffe", notes: "<p>x</p>")
    patch "/api/v1/academio/ideas/#{idea.id}", headers: ORIGINE, as: :json,
          params: { notes: %(<p>x</p><action-text-attachment signed-id="#{envoi(user: users(:two))}"></action-text-attachment>) }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur
    post "/api/v1/academio/ideas", headers: ORIGINE, as: :json,
         params: { title: "Neuve", notes: %(<p>x</p><action-text-attachment signed-id="#{envoi(hub: hubs(:catalunya))}"></action-text-attachment>) }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur
  end

  test "idée : des notes avec une image d'adresse relative restent telles quelles, 422 notes_not_editable" do
    idea = @hub.idea_notes.create!(title: "Greffe", notes: "<p>Avant</p>")
    ActionText::RichText.where(record: idea, name: "notes").update_all(body: VIDEO)
    get "/api/v1/my/academy/ideas/#{idea.id}"
    f = JSON.parse(response.body).dig("academy_idee", "idee")
    assert_equal false, f["notes_editable"]
    assert_nil f["notes_source_html"]

    patch "/api/v1/academio/ideas/#{idea.id}", headers: ORIGINE, as: :json, params: { title: "Greffe bis", notes: "<p>Écrasé</p>" }
    assert_response :unprocessable_content
    assert_equal "notes_not_editable", erreur
    assert_equal "Greffe", idea.reload.title, "rien n'est écrit"
    assert_includes idea.notes.to_s, "pomme.png"
    patch "/api/v1/academio/ideas/#{idea.id}", headers: ORIGINE, as: :json, params: { title: "Greffe bis" }
    assert_response :success, "sans le champ notes, le reste se modifie"
  end

  # ── Corps en lecture seule : refusés à l'écriture, comme à l'écran ────────

  VIDEO = %(<p>Avant</p><img src="pomme.png">).freeze

  test "type : des notes avec une image d'adresse relative restent telles quelles, 422 notes_not_editable" do
    @type.update!(notes: "<p>Avant</p>")
    ActionText::RichText.where(record: @type, name: "notes").update_all(body: VIDEO)
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { name: "Taille bis", notes: "<p>Écrasé</p>" }
    assert_response :unprocessable_content
    assert_equal "notes_not_editable", erreur
    assert_equal "Taille", @type.reload.name, "rien n'est écrit"
    assert_includes @type.notes.to_s, "pomme.png"
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { name: "Taille bis" }
    assert_response :success, "sans le champ notes, le reste se modifie"
  end

  test "workflow : le message d'une action avec une image d'adresse relative reste tel quel, 422 body_not_editable" do
    step = @type.workflow_steps.create!(title: "Infos", phase: "before", anchor: "first_day", offset_days: -7, at_time: "09:00")
    action = step.actions.create!(kind: "email", title: "Infos", subject: "On se voit", body: "<p>Le plan</p>", recipients: %w[participants])
    ActionText::RichText.where(record: action, name: "body").update_all(body: VIDEO)
    patch "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step.id}", headers: ORIGINE, as: :json,
          params: { actions: [ { id: action.id, kind: "email", title: "Infos", subject: "On se voit", recipients: %w[participants], body: "<p>Écrasé</p>" } ] }
    assert_response :unprocessable_content
    assert_equal "body_not_editable", erreur
    assert_includes action.reload.body.to_s, "pomme.png"
    patch "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step.id}", headers: ORIGINE, as: :json,
          params: { actions: [ { id: action.id, kind: "email", title: "Infos", subject: "Autre objet", recipients: %w[participants] } ] }
    assert_response :success, "sans le champ body, l'action se modifie"
    assert_includes action.reload.body.to_s, "pomme.png"
  end

  test "contact Academy : des notes avec une image d'adresse relative restent telles quelles, 422 notes_not_editable" do
    @contact.update!(notes: "<p>Avant</p>")
    ActionText::RichText.where(record: @contact, name: "notes").update_all(body: VIDEO)
    patch "/api/v1/my/academy/contacts/#{@contact.id}", headers: ORIGINE, as: :json, params: { contact: { notes: "<p>Écrasé</p>" } }
    assert_response :unprocessable_content
    assert_equal "notes_not_editable", erreur
    assert_includes @contact.reload.notes.to_s, "pomme.png"
  end

  test "contact du carnet : des notes avec une image d'adresse relative restent telles quelles, 422 notes_not_editable" do
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "contacto") { |g| g.granted_by = @moi }
    @contact.update!(notes: "<p>Avant</p>")
    ActionText::RichText.where(record: @contact, name: "notes").update_all(body: VIDEO)
    patch "/api/v1/my/contacts/#{@contact.id}", headers: ORIGINE, as: :json, params: { contact: { notes: "<p>Écrasé</p>" } }
    assert_response :unprocessable_content
    assert_equal "notes_not_editable", erreur
    assert_includes @contact.reload.notes.to_s, "pomme.png"
  end
end
