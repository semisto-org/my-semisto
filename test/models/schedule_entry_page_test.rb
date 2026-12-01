require "test_helper"

# G9.1 — lien modèle ScheduleEntry ↔ page riche (Document enfant de la Recording
# de l'événement, via parent_id). Aucune migration : la page est un recordable
# ordinaire dont le parent est la Recording de l'événement.
class ScheduleEntryPageTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @event = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.current), title: "Atelier")
    @entry = @event.recordable
  end

  def compose_page(title: "Compte-rendu — Atelier", status: "active")
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @event,
      recordable: Document.new, title: title)
    rec.recordable.update!(body: "<div>Corps</div>")
    rec.update!(status: status) unless status == "active"
    rec.recordable
  end

  test "page? est faux tant qu'aucun Document enfant n'existe" do
    assert_not @entry.page?
    assert_nil @entry.page
  end

  test "page renvoie le Document enfant de l'événement" do
    doc = compose_page
    assert @entry.page?
    assert_equal doc, @entry.page
    assert_equal @event, @entry.page.recording.parent
  end

  test "une page mise à la corbeille n'est pas retournée (portée active)" do
    page = compose_page
    page.recording.trash!
    assert_not @entry.page?
    assert_nil @entry.page
  end

  test "un enfant non-Document (ex. commentaire) ne compte pas comme page" do
    @event.comment!(creator: @user, body: "coucou")
    assert_not @entry.page?
  end
end
