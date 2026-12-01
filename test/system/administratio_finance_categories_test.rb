require "application_system_test_case"

# 2026-10-22 — Administratif › Catégories : l'écran, de l'ajout à la suppression
# d'une catégorie utilisée (ses pièces vont vers une autre catégorie).
class AdministratioFinanceCategoriesSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)
    Current.set(user: @user) do
      %w[Loyer Matériel Semences Déplacements].each { |l| @hub.add_finance_category!(label: l, kind: "expense") }
      @hub.add_finance_category!(label: "Dons", kind: "revenue")
      @hub.add_finance_category!(label: "Divers")
      { "Matériel" => 3, "Loyer" => 2, "Petit outillage" => 2, "Semences" => 1 }.each do |label, n|
        n.times do |i|
          @hub.expenses.create!(name: "#{label} #{i + 1}", amount_excl_vat_euros: "40", vat_rate: "21",
                                status: "processing", invoice_date: Date.new(2026, 9, 1 + i), category: label)
        end
      end
      @hub.revenues.create!(name: "Don", amount_excl_vat_cents: 5_000, vat_rate: "0", status: "received",
                            date: Date.new(2026, 9, 3), received_at: Date.new(2026, 9, 3), category: "Dons")
    end
  end

  test "renommer, puis supprimer une catégorie utilisée en déplaçant ses pièces" do
    sign_in_as @user
    visit administratio_finance_categories_path
    assert_selector "h1", text: "Catégories"
    assert_selector "[data-testid=finance-category-hors-liste]", text: "Petit outillage"
    capture "1-liste"

    find("[data-testid=finance-category][data-label='Matériel'] summary").click
    within("[data-testid=finance-category][data-label='Matériel']") do
      assert_selector "[data-testid=finance-category-delete-move]"
    end
    capture "2-categorie-ouverte"

    within("[data-testid=finance-category][data-label='Matériel'] [data-testid=finance-category-edit]") do
      find("input[name='finance_category[label]']").set("Matériel et outillage")
    end
    js_submit "[data-testid=finance-category][data-label='Matériel'] [data-testid=finance-category-edit] input[type=submit]"
    assert_text "3 pièces ont suivi."
    assert_equal 3, @hub.expenses.where(category: "Matériel et outillage").count
    capture "3-renommee"

    semences = @hub.finance_categories.find_by!(label: "Semences")
    find("[data-testid=finance-category][data-label='Semences'] summary").click
    within("[data-testid=finance-category][data-label='Semences']") do
      find("select[name=replace_with]").select("Matériel et outillage")
    end
    accept_confirm do
      find("[data-testid=finance-category][data-label='Semences'] [data-testid=finance-category-delete-move] input[type=submit]").click
    end
    assert_text "Catégorie supprimée."
    assert_not FinanceCategory.exists?(semences.id)
    assert_equal 4, @hub.expenses.where(category: "Matériel et outillage").count
    capture "4-supprimee"
  end

  private

  def capture(nom)
    dir = ENV["CAPTURES_DIR"].presence
    return unless dir
    FileUtils.mkdir_p(dir)
    page.current_window.resize_to(1440, 1300)
    page.save_screenshot(File.join(dir, "#{nom}-desktop.png"))
  end
end
