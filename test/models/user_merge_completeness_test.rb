require "test_helper"

# Probe de complétude de la fusion de comptes (#549, critère « un test qui
# rougit si une association est oubliée » — même doctrine que la probe du •••
# de gestion) : TOUTE référence de la base vers `users` (et vers `members`,
# l'identité ASBL suivant son compte) doit être déclarée dans un registre de
# UserMerge. Deux sources, parce qu'aucune ne suffit seule : les contraintes FK
# de la base (attrapent les tables sans modèle) ET les réflexions belongs_to
# (attrapent les colonnes SANS contrainte — card_assignments.user_id et
# column_collapses.user_id en sont, réellement).
class UserMergeCompletenessTest < ActiveSupport::TestCase
  def references_to(klass)
    conn = ActiveRecord::Base.connection
    from_fks = conn.tables.flat_map do |table|
      conn.foreign_keys(table)
          .select { |fk| fk.to_table == klass.table_name }
          .map { |fk| "#{table}.#{fk.column}" }
    end

    Rails.application.eager_load!
    from_reflections = ApplicationRecord.descendants.reject(&:abstract_class?).flat_map do |model|
      model.reflect_on_all_associations(:belongs_to).reject(&:polymorphic?).filter_map do |ref|
        target = begin
          ref.klass
        rescue NameError
          nil
        end
        "#{model.table_name}.#{ref.foreign_key}" if target == klass
      end
    end

    (from_fks + from_reflections).uniq.sort
  end

  test "toute référence vers users porte une stratégie de fusion" do
    expected = references_to(User)
    covered = (UserMerge::MOVES.keys + UserMerge::DISCARDS + UserMerge::SPECIALS).sort

    manquantes = expected - covered
    assert_empty manquantes,
      "références vers User sans stratégie dans UserMerge : #{manquantes.join(', ')} — " \
      "déclare-les dans MOVES (réécrite, avec dedupe: si un index unique l'exige), " \
      "DISCARDS (meurt avec l'absorbé, en le justifiant) ou SPECIALS (mécanique dédiée)."

    fantomes = covered - expected
    assert_empty fantomes,
      "stratégies UserMerge pour des références qui n'existent plus : #{fantomes.join(', ')}"
  end

  test "toute référence vers members porte une stratégie de fusion" do
    expected = references_to(Member)
    covered = (UserMerge::MEMBER_MOVES.keys + UserMerge::MEMBER_SPECIALS).sort

    manquantes = expected - covered
    assert_empty manquantes,
      "références vers Member sans stratégie dans UserMerge : #{manquantes.join(', ')} — " \
      "déclare-les dans MEMBER_MOVES ou MEMBER_SPECIALS."

    fantomes = covered - expected
    assert_empty fantomes,
      "stratégies UserMerge pour des références Member qui n'existent plus : #{fantomes.join(', ')}"
  end
end
