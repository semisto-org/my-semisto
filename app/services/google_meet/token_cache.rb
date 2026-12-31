module GoogleMeet
  # Le jeton d'accès rendu par Google vaut environ une heure. Le redemander à
  # chaque lien créé serait un aller-retour réseau de plus pour rien — et un
  # échange de plus à rater. On en garde donc UN, en mémoire du processus.
  #
  # Trois choix, et ils sont là pour éviter l'état partagé fragile :
  #   • UN seul jeton, jamais une collection : le compte autorisé est unique ;
  #   • en MÉMOIRE du processus, pas dans Solid Cache ni sur disque — un jeton
  #     d'accès est un secret, et un secret qui ne survit pas au redémarrage est
  #     un secret de moins à faire vivre quelque part ;
  #   • indexé par l'EMPREINTE des identifiants (`Config.fingerprint`, un
  #     SHA-256 — jamais les valeurs) : le jour où le jeton de rafraîchissement
  #     tourne, l'empreinte change et le cache ne peut pas servir l'ancien.
  module TokenCache
    # La marge avant expiration : on préfère un échange de trop à un jeton qui
    # expire entre notre vérification et l'arrivée de la requête chez Google.
    MARGIN = 60

    @lock = Mutex.new
    @entry = nil

    module_function

    # Le jeton en cache s'il est encore bon, sinon celui que rend le bloc. Le
    # bloc doit rendre `[ jeton, durée_de_vie_en_secondes ]`. Il s'exécute sous
    # verrou : deux réunions créées en même temps font UN échange, pas deux.
    def fetch(fingerprint, maintenant: Time.now.to_i)
      @lock.synchronize do
        entry = @entry
        if entry && entry[:empreinte] == fingerprint && entry[:expire_le] > maintenant + MARGIN
          entry[:jeton]
        else
          token, duration = yield
          @entry = { empreinte: fingerprint, jeton: token, expire_le: maintenant + duration.to_i }
          token
        end
      end
    end

    # Jeter le jeton — après un refus de Google (le jeton d'accès peut avoir été
    # révoqué en cours de route), et entre deux tests.
    def reset! = @lock.synchronize { @entry = nil }
  end
end
