require "test_helper"

# ISC-1235/1242 (#1242) — LES HEURES HORS FORFAIT CLIENT, AU MODÈLE.
#
# Une heure « hors forfait » est une heure FACTURABLE qui dépasse ce que le
# client a acheté. Appliquée à du Semos, l'idée ne veut rien dire — il n'y a pas
# de forfait à dépasser sur du temps qui n'est pas vendu. L'invariant est donc
# écrit deux fois, et ces tests gardent les deux : la validation (pour que le
# refus porte sa phrase) et la contrainte de base (pour qu'aucun chemin ne la
# contourne).
class TimesheetBeyondPackageTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
  end

  def sheet(billable: true, beyond_package: false)
    Timesheet.new(user: @user, worked_on: Date.current, hours: 2,
                  billable: billable, beyond_package: beyond_package)
  end

  # ISC-1242 — le défaut est FAUX, et c'est ce qui rend le backfill inutile :
  # aucune des lignes existantes n'a jamais déclaré d'heure hors forfait.
  test "une ligne neuve n'est pas hors forfait" do
    assert_not Timesheet.new.beyond_package?
    assert sheet.valid?
  end

  test "une heure facturable peut être hors forfait" do
    assert sheet(billable: true, beyond_package: true).valid?
  end

  test "une heure Semos ne peut jamais être hors forfait" do
    sheet = self.sheet(billable: false, beyond_package: true)

    assert_not sheet.valid?
    assert_includes sheet.errors.full_messages.join(" "), "hors forfait"
    # Le message est en FRANÇAIS et composé : sans l'entrée
    # `activerecord.attributes.timesheet.beyond_package`, il commencerait par
    # « Beyond package ».
    assert_match(/facturable/, sheet.errors.full_messages.to_sentence)
  end

  test "une heure Semos ordinaire reste valide" do
    assert sheet(billable: false, beyond_package: false).valid?
  end

  # La contrainte de base, celle que `update_column` ne contourne pas : la
  # validation seule laisserait passer une console, un import ou un `update_all`.
  test "la base refuse l'invariant même en contournant la validation" do
    sheet = self.sheet(billable: true, beyond_package: true)
    sheet.save!(validate: false)

    assert_raises ActiveRecord::StatementInvalid do
      Timesheet.where(id: sheet.id).update_all(billable: false)
    end
  end

  # ISC-1242 — AUCUN BACKFILL : une ligne écrite avant la colonne se relit telle
  # quelle, hors forfait à faux, et reste modifiable sans rien déclarer.
  test "une ligne existante reste inchangée et modifiable" do
    sheet = self.sheet.tap(&:save!)

    assert_not sheet.reload.beyond_package?
    assert sheet.update(hours: 3)
    assert_not sheet.reload.beyond_package?
  end
end
