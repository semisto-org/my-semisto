# ISC-1234 (#1241) — LE JOURNAL DIT SI C'ÉTAIT UN MEMBRE OU UN ADMIN.
#
# Tant que l'impersonation ne visait que des admins de hub, la question ne se
# posait pas : la réponse était toujours « admin ». Maintenant qu'un superadmin
# entre dans la peau de n'importe qui, l'audit a besoin de savoir de QUEL écran
# il s'agissait — l'affaire n'a pas la même portée selon qu'on regarde la page
# d'un membre ordinaire ou celle d'un admin.
#
# Le rôle est figé À L'ENTRÉE et jamais relu depuis la `Membership` : celle-ci
# peut changer, ou disparaître, des mois après la session. Un journal qui
# rejoint le présent n'est plus un journal.
#
# Nullable : les lignes déjà écrites ne peuvent pas répondre honnêtement, et on
# préfère un trou avoué à une valeur reconstituée après coup.
class AddTargetRoleToImpersonationSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :impersonation_sessions, :target_role, :string
  end
end
