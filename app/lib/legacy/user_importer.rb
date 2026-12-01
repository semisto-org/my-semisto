module Legacy
  # Patron de référence (ISC-226) pour les importeurs de domaine des Phases 6-9.
  # Importe la table legacy `users` vers `User` avec fusion par email :
  #   • email déjà présent en prod → enrichit les champs vides de l'utilisateur ;
  #   • email inconnu → crée l'utilisateur (mot de passe aléatoire, reset ensuite).
  #
  # Usage :
  #   Legacy::UserImporter.new.run(rows)   # rows = [{ id:, email:, name:, locale: }, …]
  #
  # Rejouer le même run ne crée aucun doublon : les lignes déjà mappées passent en
  # `unchanged`. C'est exactement le contrat que chaque importeur de domaine hérite.
  class UserImporter < Importer
    def legacy_table = "users"
    def target_class = User

    private

    def attributes(row)
      # #1063 — la ligne legacy porte UN nom complet ; on le découpe au premier
      # espace, comme la reprise. Deux clés plutôt qu'une : `enrich` n'écrit que
      # les champs VIDES de l'existant, et il doit pouvoir décider moitié par
      # moitié. Passer `full_name` ici casserait ce contrat — la méthode répond
      # toujours quelque chose (repli e-mail), donc plus rien ne serait jamais
      # vu comme vide, donc plus rien ne serait jamais enrichi.
      first_name, last_name = UserNameBackfill.split(row[:name])
      { email_address: row[:email], first_name: first_name, last_name: last_name, locale: row[:locale] }.compact
    end

    # Mot de passe requis (has_secure_password) mais inconnu à l'import : aléatoire,
    # l'utilisateur le réinitialise via « lien de connexion ».
    def create_only_attributes(_row)
      { password: SecureRandom.base58(24) }
    end

    # Fusion par email (décision ISA 2026-07-02 c).
    def match_existing(row)
      merge_by_email(User.all, row[:email])
    end
  end
end
