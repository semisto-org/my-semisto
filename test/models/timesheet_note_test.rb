require "test_helper"

# #1139 — LA BORNE DE LA NOTE, et la seule chose qui la rende sûre : elle ne
# s'applique QU'À LA CRÉATION.
#
# `maxlength` sur le champ du tiroir borne ce qu'on tape ; ce fichier borne ce
# qui s'écrit. Sans la validation modèle, un POST forgé — ou l'API — poserait
# une tirade de 5 000 caractères sur la ligne d'un registre.
#
# Mais la borner à l'ÉDITION aussi rendrait invalides des lignes qu'on n'a pas
# écrites : l'import legacy a posé des descriptions bien plus longues, et
# corriger deux heures mal pointées sur l'une d'elles échouerait sur un texte
# qu'on ne veut pas tronquer. C'est le seul vrai piège de cette issue, et c'est
# ce que le second test garde.
class TimesheetNoteTest < ActiveSupport::TestCase
  setup { @user = users(:one) }

  def ligne(description:, persisted: false)
    ts = Timesheet.new(user: @user, worked_on: Date.current, hours: 2, description: description)
    ts.save!(validate: false) if persisted
    ts
  end

  test "la borne est écrite une seule fois, et c'est le modèle qui la porte" do
    assert_equal 140, Timesheet::NOTE_MAX
  end

  test "une note de 140 caractères passe à la création" do
    assert ligne(description: "x" * Timesheet::NOTE_MAX).valid?
  end

  test "une note de 141 caractères ne passe pas à la création" do
    ts = ligne(description: "x" * (Timesheet::NOTE_MAX + 1))
    assert_not ts.valid?
    assert_includes ts.errors.attribute_names, :description
  end

  test "une note vide ou absente passe : elle est facultative" do
    assert ligne(description: nil).valid?
    assert ligne(description: "").valid?
  end

  test "une ligne legacy de 300 caractères reste MODIFIABLE" do
    ts = ligne(description: "y" * 300, persisted: true)

    assert ts.valid?(:update), "la borne ne doit pas s'appliquer à l'édition d'une ligne existante"
    assert ts.update(hours: 3.5), "corriger les heures d'une ligne legacy doit rester possible"
    assert_equal 3.5, ts.reload.hours.to_f
    assert_equal 300, ts.description.length, "et la note longue n'est pas tronquée dans le dos de son auteur"
  end
end
