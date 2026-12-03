module Api
  module V1
    # v2 : l'Administratif en React (`/app/administratif`), dans le hub courant.
    #
    # La garde est celle de la lentille v1 (`Administratio::BaseController`,
    # `InterfaceController` → `User#granted?("administratio")`) : le scope
    # `administratio` d'`Api::V1::Administratio::BaseController`, soit le jeton ∩
    # le grant réel de la personne DANS ce hub, relu à chaque requête. Sans lui :
    # 403 `insufficient_scope`, et l'écran n'offre pas l'entrée.
    class MyAdministratifController < Administratio::BaseController
      # L'accueil : indicateurs, argent en suspens, « À traiter », échéances,
      # pièces récentes, et la coquille (barre, structures, exercices).
      def accueil
        vue = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure_demandee,
                                              annee: exercice_demande, periode_cle: params[:periode])
        render json: { administratif_accueil: vue.as_json }
      end

      # Les dépenses : la liste filtrée (paramètres de l'écran v1), ses comptes,
      # ses totaux, les colonnes de la personne, et la coquille.
      def depenses
        annee = exercice_demande
        structure = structure_demandee
        cadre = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure, annee: annee).cadre
        liste = ::Administratio::DepensesVue.new(hub: current_hub, user: Current.user, structure: structure, annee: annee, params: params)
        render json: { administratif_depenses: cadre.merge(liste.as_json) }
      end

      # La fiche d'une dépense de ce hub (404 sinon), pour le tiroir.
      def depense
        expense = current_hub.expenses.includes(:poles, :lines, :supplier_contact, :structure).find(params[:id])
        render json: { depense: ::Administratio::DepenseFiche.new(expense).as_json }
      end

      # Les fournisseurs : le répertoire filtré (paramètres de l'écran v1), ses
      # totaux, les colonnes de la personne, et la coquille. La période est
      # l'exercice choisi (celui de la structure s'il a le sien).
      def fournisseurs
        accueil = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure_demandee, annee: exercice_demande)
        liste = ::Administratio::FournisseursVue.new(hub: current_hub, user: Current.user, structure: accueil.structure,
                                                    periode: accueil.exercice_periode, params: params)
        render json: { administratif_fournisseurs: accueil.cadre.merge(liste.as_json) }
      end

      # La fiche d'un fournisseur pour le tiroir : un contact du hub (404 sinon)…
      def fournisseur
        fiche(contact: current_hub.contacts.find(params[:id]))
      end

      # …ou un nom tapé ; un nom qui désigne un seul contact rend sa fiche.
      def fournisseur_par_nom
        nom = params[:nom].to_s.squish
        return render_error("name_required", :unprocessable_content) if nom.blank?
        contact = AdministratioFournisseur.contact_au_nom(current_hub, nom)
        contact ? fiche(contact: contact) : fiche(nom: nom)
      end

      # Les colonnes d'un tableau, choisies par personne (comme
      # `Administratio::TableColumnsController`) : PATCH order[] et hidden[],
      # DELETE pour revenir aux colonnes par défaut.
      def colonnes
        table = params[:table].to_s
        return render_error("not_found", :not_found) unless ::Administratio::TableColumns::TABLES.key?(table)
        colonnes =
          if request.delete?
            ::Administratio::TableColumns.reset!(Current.user, table)
            ::Administratio::TableColumns.new(table)
          else
            ::Administratio::TableColumns.save!(Current.user, table, order: Array(params[:order]).map(&:to_s), hidden: Array(params[:hidden]).map(&:to_s))
          end
        render json: { colonnes: ::Administratio::DepensesVue.colonnes_json(colonnes, table) }
      end

      private

      # `structure_id` d'un AUTRE hub ne sélectionne rien (ISC-204) : « toutes ».
      def structure_demandee
        current_hub.structures.find_by(id: params[:structure_id]) if params[:structure_id].present?
      end

      # L'exercice : `exercice` (une année, ou « tous ») quand il est passé, sinon
      # celui que l'écran v1 retient en session pour ce hub, sinon l'année en
      # cours. Un choix fait ici est retenu de même (cookie de session), pour que
      # v1 et v2 restent sur le même exercice.
      def exercice_demande
        memoire = request.session[::Administratio::Exercice::SESSION]
        memoire = memoire.is_a?(Hash) ? memoire[current_hub.id.to_s] : nil
        choix = params[:exercice].presence
        if choix && (choix == ::Administratio::Exercice::TOUS || annee_valide(choix))
          retenir(choix) if @current_api_token.is_a?(SessionApiToken)
          memoire = choix
        end
        return nil if memoire == ::Administratio::Exercice::TOUS
        annee_valide(memoire) || Date.current.year
      end

      def fiche(contact: nil, nom: nil)
        accueil = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure_demandee, annee: exercice_demande)
        f = AdministratioFournisseur.new(current_hub, contact: contact, nom: nom, structure: accueil.structure,
                                         annee: accueil.annee, periode: accueil.exercice_periode)
        render json: { fournisseur: ::Administratio::FournisseurFiche.new(f).as_json }
      end

      def retenir(choix)
        memoire = request.session[::Administratio::Exercice::SESSION]
        memoire = memoire.is_a?(Hash) ? memoire.dup : {}
        memoire[current_hub.id.to_s] = choix.to_s
        request.session[::Administratio::Exercice::SESSION] = memoire
      end

      def annee_valide(valeur)
        a = valeur.to_s.to_i
        a if a.between?(2000, 2100)
      end
    end
  end
end
