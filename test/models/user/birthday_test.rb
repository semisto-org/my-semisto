require "test_helper"

# 2026-10-28 (Michael) — l'anniversaire : jour et mois, sans année.
class User::BirthdayTest < ActiveSupport::TestCase
  setup { @user = users(:one) }

  test "jour et mois vont ensemble, et doivent exister" do
    assert @user.update(birthday_day: 29, birthday_month: 2), "le 29 février est une date"
    assert @user.update(birthday_day: nil, birthday_month: nil), "les deux vides = pas d'anniversaire"
    assert_not @user.update(birthday_day: 31, birthday_month: 4)
    assert_not @user.update(birthday_day: 12, birthday_month: nil)
    assert_not @user.update(birthday_day: nil, birthday_month: 5)
    assert_not @user.update(birthday_day: 0, birthday_month: 5)
    assert_not @user.update(birthday_day: 3, birthday_month: 13)
  end

  test "le 29 février se fête le 28 les années non bissextiles" do
    @user.update!(birthday_day: 29, birthday_month: 2)
    assert_equal Date.new(2028, 2, 29), @user.birthday_in(2028)
    assert_equal Date.new(2027, 2, 28), @user.birthday_in(2027)
  end

  test "une plage qui enjambe le Nouvel An trouve les deux années" do
    @user.update!(birthday_day: 2, birthday_month: 1)
    users(:two).update!(birthday_day: 30, birthday_month: 12)

    jours = User.birthdays_by_day(User.where(id: [ users(:one).id, users(:two).id ]), Date.new(2026, 11, 30)..Date.new(2027, 1, 3))
    assert_equal [ users(:one) ], jours[Date.new(2027, 1, 2)]
    assert_equal [ users(:two) ], jours[Date.new(2026, 12, 30)]
    assert_equal 2, jours.size
  end
end
