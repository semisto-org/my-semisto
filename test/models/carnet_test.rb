require "test_helper"

# 2026-10-23 — les carnets : PDF obligatoire, auteurs ordonnés pris parmi les
# membres du hub, brouillon invisible des membres.
class CarnetTest < ActiveSupport::TestCase
  include ActionDispatch::TestProcess::FixtureFile
  setup do
    @hub = hubs(:wallonie)
    @one = members(:one_member)
    @two = members(:two_member)
  end

  def pdf = fixture_file_upload("document.pdf", "application/pdf")

  test "un carnet demande un titre et un PDF" do
    carnet = @hub.carnets.new
    refute carnet.apply({ title: " " })
    assert carnet.errors.of_kind?(:title, :blank)
    assert carnet.errors.of_kind?(:pdf, :blank)
  end

  test "un fichier qui n'est pas un PDF est refusé" do
    carnet = @hub.carnets.new
    refute carnet.apply({ title: "Greffe" }, pdf: fixture_file_upload("sample.txt", "text/plain"))
    assert carnet.errors.of_kind?(:pdf, :not_a_pdf)
  end

  test "les auteurs gardent leur ordre et ne viennent que des membres du hub" do
    stranger = Member.create!(email: "ailleurs@example.com", name: "Ailleurs", locale: "fr")
    carnet = @hub.carnets.new
    assert carnet.apply({ title: "Greffe" }, pdf: pdf, author_ids: [ @two.id, stranger.id, @one.id ])
    assert_equal [ @two, @one ], carnet.reload.authors.to_a

    assert carnet.apply({}, author_ids: [ @one.id ])
    assert_equal [ @one ], carnet.reload.authors.to_a
    assert carnet.apply({ title: "Greffe 2" }) # author_ids absent : on n'y touche pas
    assert_equal [ @one ], carnet.reload.authors.to_a
  end

  test "seuls les carnets en ligne des hubs du membre lui sont visibles" do
    draft = @hub.carnets.create!(title: "Brouillon", pdf: pdf)
    online = @hub.carnets.create!(title: "En ligne", pdf: pdf, published_at: Time.current)
    other_hub = Hub.where.not(id: @one.member_enrollments.select(:hub_id)).first ||
                Hub.create!(name: "Ailleurs", slug: "ailleurs-#{SecureRandom.hex(3)}")
    elsewhere = other_hub.carnets.create!(title: "Ailleurs", pdf: pdf, published_at: Time.current)

    visible = Carnet.visible_to(@two)
    assert_includes visible, online
    refute_includes visible, draft
    refute_includes visible, elsewhere
  end

  test "publier puis retirer" do
    carnet = @hub.carnets.create!(title: "Greffe", pdf: pdf)
    refute carnet.published?
    carnet.publish!
    assert carnet.published?
    carnet.unpublish!
    refute carnet.reload.published?
  end

  test "un membre supprimé quitte la signature, le carnet reste" do
    member = Member.create!(email: "auteur@example.com", name: "Auteur", locale: "fr")
    member.member_enrollments.create!(hub: @hub, structure: structures(:semisto_asbl), status: "active")
    carnet = @hub.carnets.new
    assert carnet.apply({ title: "Greffe" }, pdf: pdf, author_ids: [ member.id ])
    member.member_enrollments.destroy_all
    member.destroy!
    assert_empty carnet.reload.authors
  end
end
