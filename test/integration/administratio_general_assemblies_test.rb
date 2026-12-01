require "test_helper"

# Epic #355 (P5) — Administratio « AG » : liste (prochaine mise en avant), CRUD,
# documents attachés (upload + purge unitaire), isolation hub.
class AdministratioGeneralAssembliesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "la liste met la prochaine AG en avant et l'exclut de l'historique" do
    passee = @hub.general_assemblies.create!(held_on: Date.current - 1.year, title: "AG 2025")
    prochaine = @hub.general_assemblies.create!(held_on: Date.current + 1.month, title: "AG de rentrée")

    get administratio_general_assemblies_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.general_assemblies.title")
    assert_select "[data-testid=next-assembly]", text: /AG de rentrée/
    assert_select "[data-testid=assembly-row]", count: 1
    assert_match passee.title, response.body
    assert_select "[data-testid=administratio-tab-general_assemblies][aria-current=page]"
  end

  test "l'état vide offre l'action de planifier la première AG" do
    get administratio_general_assemblies_path
    assert_response :success
    assert_select "[data-testid=empty-action]", text: I18n.t("administratio.general_assemblies.empty_cta")
  end

  test "créer une AG avec documents" do
    file = fixture_file_upload_from_string("Convocation AG", "convocation.txt")
    assert_difference -> { @hub.general_assemblies.count }, 1 do
      post administratio_general_assemblies_path, params: { general_assembly: {
        held_on: (Date.current + 2.months).to_s, title: "AG extraordinaire", notes: "Ordre du jour à venir.",
        documents: [ file ]
      } }
    end
    assembly = @hub.general_assemblies.order(:id).last
    assert_equal "AG extraordinaire", assembly.title
    assert assembly.documents.attached?
    assert_equal "convocation.txt", assembly.documents.first.filename.to_s
  end

  test "sans date l'AG est refusée" do
    assert_no_difference -> { GeneralAssembly.count } do
      post administratio_general_assemblies_path, params: { general_assembly: { held_on: "", title: "Sans date" } }
    end
    assert_response :unprocessable_entity
  end

  test "modifier une AG ajoute des documents sans écraser les existants" do
    assembly = @hub.general_assemblies.create!(held_on: Date.current + 1.month)
    assembly.documents.attach(io: StringIO.new("Convocation"), filename: "convocation.txt", content_type: "text/plain")

    patch administratio_general_assembly_path(assembly), params: { general_assembly: {
      held_on: assembly.held_on.to_s, title: "AG mise à jour",
      documents: [ fixture_file_upload_from_string("PV", "pv.txt") ]
    } }
    assert_redirected_to administratio_general_assemblies_path
    assembly.reload
    assert_equal "AG mise à jour", assembly.title
    assert_equal %w[convocation.txt pv.txt], assembly.documents.map { |d| d.filename.to_s }.sort
  end

  test "purge_document retire un seul document" do
    assembly = @hub.general_assemblies.create!(held_on: Date.current + 1.month)
    assembly.documents.attach(io: StringIO.new("A"), filename: "a.txt", content_type: "text/plain")
    assembly.documents.attach(io: StringIO.new("B"), filename: "b.txt", content_type: "text/plain")

    delete purge_document_administratio_general_assembly_path(assembly, document_id: assembly.documents.first.id)
    assert_redirected_to edit_administratio_general_assembly_path(assembly)
    perform_enqueued_jobs
    assert_equal [ "b.txt" ], assembly.reload.documents.map { |d| d.filename.to_s }
  end

  test "supprimer une AG" do
    assembly = @hub.general_assemblies.create!(held_on: Date.current - 1.month)
    assert_difference -> { @hub.general_assemblies.count }, -1 do
      delete administratio_general_assembly_path(assembly)
    end
  end

  test "une AG d'un autre hub est introuvable (404)" do
    other = hubs(:catalunya).general_assemblies.create!(held_on: Date.current + 1.month)
    get edit_administratio_general_assembly_path(other)
    assert_response :not_found
  end

  private

  # Fichier uploadable construit en mémoire (pas de fixture disque nécessaire).
  def fixture_file_upload_from_string(content, filename)
    Rack::Test::UploadedFile.new(StringIO.new(content), "text/plain", original_filename: filename)
  end
  # Bug Michael 2026-07-23 : avec des documents attachés, le bouton Enregistrer
  # sortait du formulaire (chaque « Supprimer » est un form ; imbriqué, il éjecte
  # le submit). La liste des documents doit vivre HORS du form de l'AG.
  test "édition avec documents : Enregistrer dans le form, Supprimer hors du form" do
    assembly = @hub.general_assemblies.create!(held_on: Date.current + 1.month)
    assembly.documents.attach(io: StringIO.new("premier"), filename: "un.txt", content_type: "text/plain")

    get edit_administratio_general_assembly_path(assembly)
    assert_response :success
    # Le submit est bien DANS le formulaire de l'AG.
    assert_select "form[data-testid=assembly-form] input[type=submit]"
    # Le « Supprimer » d'un document n'est PAS imbriqué dans ce formulaire…
    assert_select "form[data-testid=assembly-form] [data-testid=purge-document]", count: 0
    # …il vit dans la section documents, hors du form.
    assert_select "[data-testid=attached-documents] [data-testid=purge-document]"
  end
end
