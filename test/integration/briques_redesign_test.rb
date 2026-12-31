require "test_helper"

# Redesign 2026-10-24 (PR 3) — les briques partagées se rendent seules, avant
# d'être branchées dans les écrans par les PR suivantes.
class BriquesRedesignTest < ActionView::TestCase
  include RedesignHelper
  include QuandHelper

  test "le badge de pôle écrit le nom du pôle, la couleur ne fait que signer" do
    html = render(partial: "shared/pole_badge", locals: { pole: :academy })
    assert_includes html, "Academy"
    assert_includes html, "var(--color-pole-academy-tint)"
    assert_includes html, "data-pole=\"academy\""
    assert_equal "", render(partial: "shared/pole_badge", locals: { pole: nil }).strip
  end

  test "la pastille de statut porte une icône et un mot" do
    html = render(partial: "shared/status_pill", locals: { kind: :alerte, label: "En retard · 5 j" })
    assert_includes html, "En retard · 5 j"
    assert_includes html, "<svg"
    assert_includes html, "bg-alerte-bg text-alerte-fg"
  end

  test "le groupe d'avatars se nomme et ne montre que quatre visages" do
    people = %w[Margot Patrick Camille Michael Julie Youssef].each_with_index.map do |first_name, i|
      User.new(id: 9000 + i, first_name: first_name, last_name: "Test", email_address: "#{first_name.downcase}@exemple.invalid")
    end
    html = render(partial: "shared/avatar_group", locals: { users: people })
    assert_includes html, "Margot, Patrick, Camille, Michael et 2 autres"
    assert_includes html, "+2"
    assert_equal 4, html.scan("tn-avatar").size
  end

  test "l'en-tête de page : un h1 en serif, des actions à droite" do
    html = render(partial: "shared/page_header",
                  locals: { title: "Academy", pole: :academy, subtitle: "Les formations du hub.", actions: "<a>Nouvelle activité</a>".html_safe })
    assert_includes html, "<h1 class=\"tn-titre-page"
    assert_includes html, "data-testid=\"page-actions\""
    assert_includes html, "ml-auto"
    assert_includes html, "data-pole=\"academy\""
  end

  test "les onglets de section marquent l'onglet courant" do
    html = render(partial: "shared/section_tabs", locals: {
      pole: :academy,
      tabs: [ { label: "Aujourd'hui", path: "/a", current: true }, { label: "Planning", path: "/b", count: 3 } ]
    })
    assert_includes html, "aria-current=\"page\""
    assert_includes html, "--onglet: var(--color-pole-academy)"
    assert_includes html, ">3<"
  end

  test "l'état vide pose la pousse sur le vert pâle" do
    html = render(partial: "shared/empty", locals: { heading: "Rien n'attend de geste." })
    assert_includes html, "bg-vertpale"
    assert_includes html, "data-testid=\"pousse\""
    assert_includes html, "Rien n&#39;attend de geste."
  end

  test "le toast s'annonce sans voler le focus" do
    html = render(partial: "shared/toast", locals: { message: "Dépense enregistrée" })
    assert_includes html, "role=\"status\""
    assert_includes html, "Dépense enregistrée"
  end
end
