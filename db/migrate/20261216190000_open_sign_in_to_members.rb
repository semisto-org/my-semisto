# 2026-12-16 (Michael) — une seule porte, my.semisto.org, pour tout le monde :
# un membre de l'ASBL SANS compte de l'app se connecte aussi par mot de passe
# ou par code à usage unique (OTP).
#   - members.password_digest : son mot de passe, facultatif (choisi par
#     « Mot de passe oublié ? ») ;
#   - login_codes.member_id : un code peut appartenir à un compte (user_id)
#     OU à un membre sans compte (member_id), jamais aux deux.
class OpenSignInToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :password_digest, :string

    change_column_null :login_codes, :user_id, true
    add_reference :login_codes, :member, foreign_key: true, index: false
    add_index :login_codes, %i[member_id created_at]
    add_check_constraint :login_codes, "num_nonnulls(user_id, member_id) = 1", name: "login_codes_one_owner"
  end
end
