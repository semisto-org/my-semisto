require "test_helper"
require "rake"

# 2026-12-15 — retrait du Terranova Builder : `builder:remove_product_hub`
# supprime le hub « Terranova », ses projets, les demandes et ce qui s'y
# rattache. Sans CONFIRM, un inventaire ; relancée, elle n'a plus rien à faire.
class BuilderRemoveProductHubTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("builder:remove_product_hub")
    @user = users(:one)
    @hub = Hub.create!(name: "Terranova", slug: "terranova").tap(&:ensure_default_structure!)
    @hub.memberships.create!(user: @user, role: "admin")
    @projet = Project.create!(hub: @hub, name: "Terranova Builder", kind: "circle", creator: @user)
    @projet.update_columns(kind: "builder")
    @demande = Recording.compose!(bucket: @projet, creator: @user, title: "Le calendrier saute",
                                  recordable: BuilderRequest.new(kind: "bug"))
    BuilderVote.create!(builder_request: @demande.recordable, user: @user)
    BuilderRequestTag.create!(builder_request: @demande.recordable, tag: Tag.create!(hub: @hub, name: "agenda"))
    Notification.create!(recipient: @user, actor: @user, recording: @demande, kind: "builder_status")
    @ailleurs = Project.create!(hub: hubs(:wallonie), name: "Verger", kind: "circle", creator: @user)
  end

  def run_task(confirm: nil)
    task = Rake::Task["builder:remove_product_hub"]
    task.reenable
    ENV["CONFIRM"] = confirm
    capture_io { task.invoke }.first
  ensure
    ENV.delete("CONFIRM")
  end

  test "sans CONFIRM : l'inventaire, rien n'est touché" do
    sortie = run_task
    assert_match(/Demandes du Builder\s+1/, sortie)
    assert Hub.exists?(@hub.id)
    assert BuilderRequest.exists?(@demande.recordable_id)
  end

  test "avec CONFIRM : tout part, le reste du réseau ne bouge pas, et la relance n'a plus rien à faire" do
    run_task(confirm: "oui-supprimer")

    assert_not Hub.exists?(@hub.id)
    assert_not Project.exists?(@projet.id)
    assert_not Recording.exists?(@demande.id)
    assert_equal 0, BuilderRequest.count
    assert_equal 0, BuilderVote.count
    assert_equal 0, BuilderRequestTag.count
    assert_equal 0, Notification.where(kind: "builder_status").count
    assert Project.exists?(@ailleurs.id)
    assert Hub.exists?(hubs(:wallonie).id)

    assert_match(/Rien à supprimer/, run_task(confirm: "oui-supprimer"))
  end
end
