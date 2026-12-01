# ISC-210.4 — dette de sécurité corrigée : le legacy n'a AUCUN rate-limit sur la
# demande de lien. On en pose deux (par IP via Rails 8 `rate_limit`, par email via
# ce compteur) sur un store DÉDIÉ (MemoryStore) plutôt que Rails.cache : en test
# `Rails.cache` est un :null_store (ne persiste rien) et rendrait le throttle
# intestable. Le store est par-process — les workers de test parallèles sont des
# process séparés, et `reset!` (appelé en setup) garantit l'isolation inter-tests.
module MySemisto
  module AuthThrottle
    STORE = ActiveSupport::Cache::MemoryStore.new

    # Fenêtre + seuil de la garde par email (la garde par IP vit dans le
    # contrôleur via Rails `rate_limit`).
    EMAIL_LIMIT  = 5
    EMAIL_WINDOW = 1.hour

    module_function

    def store
      STORE
    end

    def reset!
      STORE.clear
    end

    # Incrémente le compteur de l'email et indique s'il DÉPASSE le seuil. Compte
    # « à la main » (read/write) pour rester agnostique du store (MemoryStore#increment
    # renvoie nil sur clé absente). Un email vide n'est jamais throttlé (l'anti-
    # énumération répond de toute façon de manière constante en amont).
    def email_exceeded?(email)
      email = email.to_s
      return false if email.blank?

      key   = "my_semisto:login:email:#{email}"
      count = store.read(key).to_i
      return true if count >= EMAIL_LIMIT

      store.write(key, count + 1, expires_in: EMAIL_WINDOW)
      false
    end
  end
end
