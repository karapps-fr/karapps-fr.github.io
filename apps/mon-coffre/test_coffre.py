"""Essais sur un coffre jetable (mots de passe d'essai uniquement)."""
import os
import tempfile
import unittest

from coffre import Coffre, generer, sauvegarder_copie

ESSAI = "essai-uniquement-1234"


class Essais(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.chemin = os.path.join(self.tmp.name, "essai.kdbx")
        self.sauv = os.path.join(self.tmp.name, "sauvegardes")
        self.c = Coffre.creer(self.chemin, ESSAI, self.sauv)

    def tearDown(self):
        self.tmp.cleanup()

    def ouvrir(self, mdp=ESSAI):
        return Coffre(self.chemin, mdp, self.sauv)

    def test_enregistrer_modifier_jeter(self):
        u = self.c.enregistrer(None, "Site", "moi", "abc", "https://exemple.test", "é à")
        self.assertEqual(self.ouvrir().entree(u).password, "abc")
        self.c.enregistrer(u, "Site", "moi", "def", "", "")
        e = self.ouvrir().entree(u)
        self.assertEqual((e.password, e.history[0].password), ("def", "abc"))
        self.c.jeter(u)
        self.assertEqual(self.ouvrir().entrees(), [])

    def test_modif_d_un_autre_appareil_conservee(self):
        autre = self.ouvrir()
        autre.enregistrer(None, "Téléphone", "a", "b", "", "")
        self.c.enregistrer(None, "PC", "c", "d", "", "")
        self.assertEqual([e.title for e in self.ouvrir().entrees()], ["PC", "Téléphone"])

    def test_mot_de_passe_maitre(self):
        with self.assertRaises(Exception):
            self.ouvrir("faux")
        self.c.changer_mot_de_passe("nouvel-essai-5678")
        self.ouvrir("nouvel-essai-5678")
        with self.assertRaises(Exception):
            self.ouvrir()

    def test_ne_pas_ecraser(self):
        with self.assertRaises(FileExistsError):
            Coffre.creer(self.chemin, ESSAI, self.sauv)

    def test_sauvegardes_limitees(self):
        for _ in range(8):
            sauvegarder_copie(self.chemin, self.sauv, garder=3)
        self.assertLessEqual(len(os.listdir(self.sauv)), 3)

    def test_generateur(self):
        mdp = generer(24)
        self.assertEqual(len(mdp), 24)
        self.assertNotEqual(mdp, generer(24))


if __name__ == "__main__":
    unittest.main()
