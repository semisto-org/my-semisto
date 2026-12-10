require "test_helper"

class DocumentVersionsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @doc = Recording.compose!(bucket: @project, creator: @user, parent: vault, recordable: Document.new, title: "Charte")
    @doc.recordable.update!(body: "<div>Version 1</div>")
  end

  test "editing a document snapshots the previous body as a version" do
    assert_difference -> { DocumentVersion.count }, 1 do
      patch document_path(@doc), params: { document: { title: "Charte", body: "<div>Version 2</div>" } }
    end
    # La page du document (corps, « Historique ») est celle de l'app React (#294) : `Document.test.tsx` et
    # `api_my_project_documents_test` (la page liste la version d'avant, assainie, la plus récente d'abord).
    assert_redirected_to document_path(@doc)
    assert_match "Version 2", @doc.recordable.reload.body.to_s
    assert_match "Version 1", @doc.recordable.document_versions.order(:created_at).last.body
  end
end
