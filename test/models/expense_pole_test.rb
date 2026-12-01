require "test_helper"

# Administratio — rattachement d'une dépense à PLUSIEURS pôles (reprise du legacy
# `expenses.poles[]`). `expenses.pole_id` n'est plus qu'un miroir déprécié : ce
# test verrouille la convergence dans les deux sens (comme `project_id` ↔ ventilations).
class ExpensePoleTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0)
    @nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1)
    @expense = @hub.expenses.create!(name: "Semences", amount_excl_vat_euros: "100", vat_rate: "6", status: "paid")
  end

  test "une dépense porte plusieurs pôles ; le miroir pole_id vaut le premier" do
    @expense.update!(pole_ids: [ @academy.id, @nursery.id ])
    assert_equal [ @academy, @nursery ].sort_by(&:id), @expense.reload.poles.sort_by(&:id)
    assert_equal @academy.id, @expense.pole_id
  end

  test "pole_id posé sans jointure (API/importeur) crée la jointure auto" do
    e = @hub.expenses.create!(name: "Godets", amount_excl_vat_euros: "50", vat_rate: "21",
                              status: "paid", pole_id: @nursery.id)
    assert_equal [ @nursery ], e.reload.poles.to_a
    assert_equal @nursery.id, e.pole_id
  end

  test "décocher tous les pôles vide aussi le miroir" do
    @expense.update!(pole_ids: [ @academy.id ])
    assert_equal @academy.id, @expense.reload.pole_id
    @expense.update!(pole_ids: [])
    assert_empty @expense.reload.poles
    assert_nil @expense.pole_id
  end

  test "le même pôle ne peut pas être rattaché deux fois" do
    @expense.update!(pole_ids: [ @academy.id ])
    duplicate = ExpensePole.new(expense: @expense, pole: @academy)
    assert_not duplicate.valid?
  end

  test "isolation hub : pas de rattachement à un pôle d'un autre hub" do
    other_hub = Hub.where.not(id: @hub.id).first || Hub.create!(name: "Autre", slug: "autre")
    foreign = other_hub.poles.create!(label: "Pôle étranger")
    join = ExpensePole.new(expense: @expense, pole: foreign)
    assert_not join.valid?
    assert_includes join.errors.attribute_names, :pole
  end

  test "supprimer la dépense supprime ses jointures" do
    @expense.update!(pole_ids: [ @academy.id, @nursery.id ])
    @expense.deletion_reason = "Doublon" # pièce numérotée (audit 2026-10-20)
    assert_difference -> { ExpensePole.count }, -2 do
      @expense.destroy!
    end
  end
end
