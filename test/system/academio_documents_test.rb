require "application_system_test_case"

# 2026-10-08 (Michael) — les Docs & Files du projet Academy dans la lentille.
# Le geste qui compte, joué au navigateur : poser un lien cloud depuis la
# lentille, y revenir, et le retrouver dans le projet. Captures desktop + mobile.
class AcademioDocumentsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by!(canonical_key: "academy")
    @project = Project.create!(hub: @hub, name: "Academy", kind: "circle", creator: @user, pole: pole, featured: true)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Conventions formateurs")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                       recordable: CloudLink.new(url: "https://docs.google.com/spreadsheets/d/abc", service: "google_drive"),
                       title: "Suivi des inscriptions 2027")
    doc = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new,
                             title: "Charte des formateur·rices")
    doc.recordable.update!(body: "<div>Accueil, horaires, matériel.</div>")
  end

  test "poser un lien cloud depuis la lentille, le retrouver dans le projet" do
    sign_in_as @user
    visit academio_documents_path(ancienne: 1)
    assert_selector "[data-testid=academio-tab-documents][aria-current=page]"
    assert_text "Suivi des inscriptions 2027"
    assert_text "Conventions formateurs"
    screenshot_responsive("academio-documents")

    find("[data-testid=vault-new-menu] summary").click
    find("[data-testid=vault-new-cloud-link]").click
    fill_in "cloud_link[url]", with: "https://docs.google.com/spreadsheets/d/budget"
    fill_in "cloud_link[title]", with: "Budget Academy 2027"
    click_on I18n.t("ui.creer")

    assert_selector "[data-testid=academio-tab-documents][aria-current=page]"
    assert_text "Budget Academy 2027"

    visit vault_path(@vault, ancienne: 1)
    assert_text "Budget Academy 2027"
  end
end
