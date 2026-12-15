# frozen_string_literal: true

require "test_helper"

class BibliothequeTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @autre = users(:two)
    @library = Library.ensure_for!(@hub, creator: @admin)
  end

  test "ensure_for! creates one library and a root vault per hub" do
    assert_predicate @library, :persisted?
    assert_equal @hub, @library.hub
    assert_equal "Vault", @library.root_recording.recordable_type
    assert_equal "Library", @library.root_recording.bucket_type
    assert_equal @library, @library.root_recording.bucket

    assert_no_difference "Library.count" do
      assert_equal @library, Library.ensure_for!(@hub, creator: @admin)
    end
  end

  test "a library recording is not a project" do
    dossier = Recording.compose!(
      bucket: @library, creator: @admin, parent: @library.root_recording,
      recordable: Vault.new, title: "Statuts"
    )
    assert_instance_of Library, dossier.bucket
    assert_not_kind_of Project, dossier.bucket
  end

  test "membre actif with open enrollment can access; left member cannot" do
    assert Bibliotheque.membre_actif?(@admin, @hub)
    assert Bibliotheque.peut_voir_dossier?(@admin, @library.root_recording)

    enrollment = @admin.member.member_enrollments.find_by!(hub: @hub)
    enrollment.update!(left_on: Date.current - 1, leave_reason: "demission")
    assert_not Bibliotheque.membre_actif?(@admin, @hub)
    assert_not Bibliotheque.peut_voir_dossier?(@admin, @library.root_recording)
  end

  test "folder restricted to a group hides content from others" do
    groupe = Group.create!(hub: @hub, name: "Bureau")
    dossier = Recording.compose!(
      bucket: @library, creator: @admin, parent: @library.root_recording,
      recordable: Vault.new, title: "Confidentiel"
    )
    VaultGroupGrant.create!(recording: dossier, group: groupe)
    GroupMembership.create!(group: groupe, user: @admin)

    assert Bibliotheque.peut_voir_dossier?(@admin, dossier)
    assert_not Bibliotheque.peut_voir_dossier?(@autre, dossier)

    fichier = Recording.compose!(
      bucket: @library, creator: @admin, parent: dossier,
      recordable: Upload.new, title: "secret.pdf"
    )
    assert Bibliotheque.peut_voir?(@admin, fichier)
    assert_not Bibliotheque.peut_voir?(@autre, fichier)
  end

  test "child folder cannot reopen a restricted parent" do
    groupe = Group.create!(hub: @hub, name: "CA")
    GroupMembership.create!(group: groupe, user: @admin)
    parent = Recording.compose!(
      bucket: @library, creator: @admin, parent: @library.root_recording,
      recordable: Vault.new, title: "Parent restreint"
    )
    VaultGroupGrant.create!(recording: parent, group: groupe)
    enfant = Recording.compose!(
      bucket: @library, creator: @admin, parent: parent,
      recordable: Vault.new, title: "Enfant ouvert"
    )

    assert_not Bibliotheque.peut_voir_dossier?(@autre, enfant)
  end

  test "Recording.in_hub includes library recordings" do
    assert_includes Recording.in_hub(@hub), @library.root_recording
  end

  test "product hub has no library" do
    produit = Hub.find_by(slug: Hub::PRODUCT_SLUG) ||
              Hub.create!(name: "Produit", slug: Hub::PRODUCT_SLUG, country: "BE", currency: "EUR")
    assert_nil Library.ensure_for!(produit, creator: @admin)
  end
end
