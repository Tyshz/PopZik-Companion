# PopZik - compagnon Windows
# Lit la musique en cours via Windows (Spotify, Deezer, navigateur...) et la
# dessine dans des images que l'addon affiche. N'utilise pas internet.
# Pour les boutons du popup, il regarde un rectangle de 40 x 8 pixels en haut à
# gauche de la fenêtre de WoW, seulement quand WoW est au premier plan.
# Il n'envoie jamais de touche ni de clic au jeu et ne lit pas sa mémoire.

$ErrorActionPreference = 'Stop'
$NbImages = 10800   # une image par seconde, même valeur que NB_IMAGES dans PopZik.lua
$Config   = Join-Path $PSScriptRoot 'wow-folder.txt'

# Textes : français si Windows est en français, anglais sinon
$FR_ = (Get-UICulture).TwoLetterISOLanguageName -eq 'fr'
function T($fr, $en) { if ($FR_) { $fr } else { $en } }
$Journal  = Join-Path $PSScriptRoot 'erreurs.txt'

function Noter($texte) {
    try { "$(Get-Date -Format s)  $texte" | Set-Content $Journal -Encoding UTF8 } catch {}
}

# Le lanceur lit ce fichier pour savoir où en est le démarrage
function Etape($texte) {
    Write-Host "  - $texte"
    try { [System.IO.File]::WriteAllText((Join-Path $PSScriptRoot 'etat.txt'), $texte) } catch {}
}
Etape 'chargement'

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic

$premier = $false
$mutex = New-Object System.Threading.Mutex($true, 'PopZikCompagnon', [ref]$premier)
if (-not $premier) {
    [void][System.Windows.Forms.MessageBox]::Show((T 'PopZik tourne déjà (icône près de l''horloge).' 'PopZik is already running (icon near the clock).'), 'PopZik')
    exit
}

try {
    Etape 'acces a la musique Windows'
    # --- Accès aux infos musique de Windows ---------------------------------
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $TManager = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
    $TProps   = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties, Windows.Media.Control, ContentType = WindowsRuntime]
    $TRef     = [Windows.Storage.Streams.IRandomAccessStreamReference, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $TFlux    = [Windows.Storage.Streams.IRandomAccessStreamWithContentType, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $TEntree  = [Windows.Storage.Streams.IInputStream, Windows.Storage.Streams, ContentType = WindowsRuntime]

    $AsTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1

    # Attend le résultat d'une opération Windows (3 secondes maximum)
    function Attendre($operation, $type) {
        $tache = $AsTask.MakeGenericMethod($type).Invoke($null, @($operation))
        if (-not $tache.Wait(3000)) { throw 'Windows ne répond pas' }
        $tache.Result
    }

    $Manager = Attendre ($TManager::RequestAsync()) $TManager

    Etape 'raccourcis clavier'
    # --- Raccourcis clavier globaux -----------------------------------------
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class PopZikTouches : Form {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mod, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    public Queue<int> Appuis = new Queue<int>();
    public bool Ajouter(int id, uint mod, uint touche) { return RegisterHotKey(this.Handle, id, mod, touche); }
    public void Retirer(int id) { UnregisterHotKey(this.Handle, id); }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x0312) Appuis.Enqueue(m.WParam.ToInt32());
        base.WndProc(ref m);
    }
}
public static class PopZikFichier {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool CreateHardLink(string nouveau, string existant, IntPtr rien);
    public static bool Lier(string nouveau, string existant) { return CreateHardLink(nouveau, existant, IntPtr.Zero); }
}
public static class PopZikEcran {
    [StructLayout(LayoutKind.Sequential)] struct PT { public int X; public int Y; }
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref PT p);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    const int Carre = 8;
    static Bitmap image = new Bitmap(Carre * 5, Carre);
    static int dernier = -1;

    // Vrais pixels, même si Windows agrandit l'affichage (125 %, 150 %...)
    public static void VraisPixels() {
        try { if (SetProcessDpiAwarenessContext(new IntPtr(-4))) return; } catch (EntryPointNotFoundException) { }
        SetProcessDPIAware();
    }
    static int Bit(int v) { return v > 160 ? 1 : (v < 95 ? 0 : 8); }
    // Couleur d'un carré : rouge = 4, vert = 2, bleu = 1 (additionnés)
    static int Couleur(int i) {
        Color c = image.GetPixel(i * Carre + Carre / 2, Carre / 2);
        return Bit(c.R) * 4 + Bit(c.G) * 2 + Bit(c.B);
    }
    // 1 = précédent, 2 = pause, 3 = suivant, 101 à 106 = playlist, 0 = pas de nouveau clic
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    public static IntPtr Devant() { return GetForegroundWindow(); }
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int mode);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h, uint mode);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint id);
    public static int ProcessusDevant() { uint id; GetWindowThreadProcessId(GetForegroundWindow(), out id); return (int)id; }
    // Revient au jeu : réduit la fenêtre de devant si elle est sur le même écran
    public static void RevenirAuJeu(IntPtr jeu) {
        IntPtr h = GetForegroundWindow();
        if (h == IntPtr.Zero || h == jeu) return;
        if (MonitorFromWindow(h, 2) == MonitorFromWindow(jeu, 2)) ShowWindow(h, 6);
        else SetForegroundWindow(jeu);
    }
    public static int LireClic() {
        IntPtr h = GetForegroundWindow();
        if (h == IntPtr.Zero) return 0;
        StringBuilder titre = new StringBuilder(128);
        GetWindowText(h, titre, 128);
        if (!titre.ToString().StartsWith("World of Warcraft")) return 0;
        PT p = new PT();
        if (!ClientToScreen(h, ref p)) return 0;
        using (Graphics g = Graphics.FromImage(image)) g.CopyFromScreen(p.X, p.Y, 0, 0, image.Size);
        int commande = 0;
        if (Couleur(0) == 5 && Couleur(1) == 3 && Couleur(4) == 6) {
            int c = Couleur(2);
            commande = c == 4 ? 1 : (c == 2 ? 2 : (c == 1 ? 3 : 0));
        }
        // Playlist : cyan puis magenta, et le numéro (1 à 6) dans la couleur
        if (Couleur(0) == 3 && Couleur(1) == 5 && Couleur(4) == 6) {
            int c = Couleur(2);
            if (c >= 1 && c <= 6) commande = 100 + c;
        }
        if (commande == 0) { dernier = -1; return 0; }
        int etat = commande * 10 + Couleur(3);
        if (etat == dernier) return 0;
        dernier = etat;
        return commande;
    }
}
'@
    [PopZikEcran]::VraisPixels()

    # --- Images -------------------------------------------------------------
    function ConvertirTga($bitmap) {
        # TGA 32 bits non compressé, lignes de bas en haut
        $l = $bitmap.Width; $h = $bitmap.Height
        $octets = New-Object byte[] (18 + $l * $h * 4)
        $octets[2] = 2
        $octets[12] = $l -band 255; $octets[13] = $l -shr 8
        $octets[14] = $h -band 255; $octets[15] = $h -shr 8
        $octets[16] = 32; $octets[17] = 8
        $bitmap.RotateFlip([System.Drawing.RotateFlipType]::RotateNoneFlipY)
        $zone = New-Object System.Drawing.Rectangle(0, 0, $l, $h)
        $donnees = $bitmap.LockBits($zone, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        [System.Runtime.InteropServices.Marshal]::Copy($donnees.Scan0, $octets, 18, $l * $h * 4)
        $bitmap.UnlockBits($donnees)
        , $octets
    }

    # Image vide : 4x4 pixels transparents
    $Vide = New-Object byte[] 82
    $Vide[2] = 2; $Vide[12] = 4; $Vide[14] = 4; $Vide[16] = 32; $Vide[17] = 8

    function CheminImage([long]$n) { Join-Path $Dossier "$($n % $NbImages).tga" }

    # L'image est écrite une seule fois, puis chaque seconde y est reliée (lien NTFS) :
    # le disque n'écrit presque rien. On supprime toujours avant d'écrire, sinon
    # toutes les images reliées changeraient en même temps.
    function EcrireSource($octets) {
        $script:octetsImage = $octets
        [System.IO.File]::Delete($Source)
        [System.IO.File]::WriteAllBytes($Source, $octets)
        $script:version++
    }
    function PoserImage([long]$n) {
        $chemin = CheminImage $n
        [System.IO.File]::Delete($chemin)
        if (-not [PopZikFichier]::Lier($chemin, $Source)) { [System.IO.File]::WriteAllBytes($chemin, $script:octetsImage) }
        $script:liens[$n] = $script:version
    }
    function ViderImage([long]$n) {
        $chemin = CheminImage $n
        [System.IO.File]::Delete($chemin)
        [System.IO.File]::WriteAllBytes($chemin, $Vide)
        $script:liens.Remove($n)
    }

    function LirePochette($props) {
        try {
            if ($null -eq $props.Thumbnail) { return $null }
            $op = $TRef.GetMethod('OpenReadAsync').Invoke($props.Thumbnail, $null)
            $flux = Attendre $op $TFlux
            $lire = [System.IO.WindowsRuntimeStreamExtensions].GetMethod('AsStreamForRead', [type[]]@($TEntree))
            $net = $lire.Invoke($null, @($flux))
            $mem = New-Object System.IO.MemoryStream
            $net.CopyTo($mem)
            $net.Dispose()
            return [System.Drawing.Image]::FromStream($mem)
        } catch { return $null }   # pas grave : on affichera une note à la place
    }

    $PoliceTitre   = New-Object System.Drawing.Font('Segoe UI', 21, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $PoliceArtiste = New-Object System.Drawing.Font('Segoe UI', 17, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $PoliceNote    = New-Object System.Drawing.Font('Segoe UI Symbol', 32, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $Coupe = New-Object System.Drawing.StringFormat([System.Drawing.StringFormatFlags]::NoWrap)
    $Coupe.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
    $Gris = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(170, 170, 180))

    # --- Playlists ----------------------------------------------------------
    # Une par ligne dans playlists.txt :  Nom | lien de partage
    $FichierListes = Join-Path $PSScriptRoot 'playlists.txt'
    $script:Listes = @(); $script:dateListes = $null

    # Transforme un lien de partage en adresse que l'application sait ouvrir.
    # Tout ce qui n'est pas un lien Spotify ou Deezer est refusé.
    function LireLien($lien) {
        if ($lien -match '^https://open\.spotify\.com/(?:intl-[a-z-]+/)?(playlist|album|artist)/([A-Za-z0-9]{10,40})(?:[?#]|$)') {
            return @{ Service = 'spotify'; Appli = "spotify:$($Matches[1]):$($Matches[2]):play"; Web = "https://open.spotify.com/$($Matches[1])/$($Matches[2])" }
        }
        if ($lien -match '^https://(?:www\.)?deezer\.com/(?:[a-z]{2}(?:-[a-z]{2})?/)?(playlist|album|artist)/([0-9]{1,20})(?:[?#]|$)') {
            $fin = "www.deezer.com/$($Matches[1])/$($Matches[2])"
            return @{ Service = 'deezer'; Appli = "deezer://$fin`?autoplay=true"; Web = "https://$fin" }
        }
        return $null
    }

    function ChargerListes {
        $date = $null
        if (Test-Path -LiteralPath $FichierListes) { $date = [System.IO.File]::GetLastWriteTimeUtc($FichierListes) }
        if ($date -eq $script:dateListes) { return }
        $script:dateListes = $date
        $script:Listes = @()
        if ($null -eq $date) { return }
        foreach ($ligne in [System.IO.File]::ReadAllLines($FichierListes)) {
            $coupe = $ligne.LastIndexOf('|')
            if ($coupe -lt 1 -or $ligne.StartsWith('#')) { continue }
            $lien = LireLien $ligne.Substring($coupe + 1).Trim()
            if ($null -eq $lien) { continue }
            $lien.Nom = $ligne.Substring(0, $coupe).Trim()
            $script:Listes += $lien
            if ($script:Listes.Count -ge 6) { break }
        }
    }

    function OuvrirListe([int]$numero) {
        if ($numero -lt 1 -or $numero -gt $script:Listes.Count) { return }
        $choix = $script:Listes[$numero - 1]
        $adresse = $choix.Web
        if (Test-Path "Registry::HKEY_CLASSES_ROOT\$($choix.Service)") { $adresse = $choix.Appli }
        Write-Host "  - playlist : $($choix.Nom)"
        $script:fenetreJeu = [PopZikEcran]::Devant()
        Start-Process $adresse
        # On attend que la musique démarre (90 secondes au plus) pour revenir au jeu
        $script:avant = "$($script:etatMusique)"
        $script:finAttente = [DateTime]::UtcNow.AddSeconds(90)
    }

    function CreerFichierListes {
        if (Test-Path -LiteralPath $FichierListes) { return }
        $aide = T '# Une playlist par ligne (6 maximum) :  Nom | lien de partage Spotify ou Deezer' '# One playlist per line (6 at most):  Name | Spotify or Deezer share link'
        [System.IO.File]::WriteAllText($FichierListes, "$aide`r`n", (New-Object System.Text.UTF8Encoding($true)))
    }

    function AjouterListe {
        $lien = "$([System.Windows.Forms.Clipboard]::GetText())".Trim()
        if ($null -eq (LireLien $lien)) {
            [void][System.Windows.Forms.MessageBox]::Show((T 'Copie d''abord le lien de partage d''une playlist Spotify ou Deezer, puis recommence.' 'First copy the share link of a Spotify or Deezer playlist, then try again.'), 'PopZik')
            return
        }
        $nom = [Microsoft.VisualBasic.Interaction]::InputBox((T 'Nom à afficher dans le jeu :' 'Name to show in the game:'), 'PopZik', '')
        $nom = $nom.Replace('|', ' ').Trim().TrimStart('#')
        if (-not $nom) { return }
        CreerFichierListes
        $debut = ''
        $actuel = [System.IO.File]::ReadAllText($FichierListes)
        if ($actuel -and -not $actuel.EndsWith("`n")) { $debut = "`r`n" }
        [System.IO.File]::AppendAllText($FichierListes, "$debut$nom | $lien`r`n", (New-Object System.Text.UTF8Encoding($false)))
    }

    # Dessine la liste : 320 x 192, 6 lignes de 32 pixels, sur fond transparent
    function DessinerListes($g) {
        $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $g.FillRectangle([System.Drawing.Brushes]::Transparent, 192, 64, 320, 192)
        $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
        ChargerListes
        $cadre = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 89, 77, 38))
        $fondLigne = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 18, 18, 24))
        $y = 64
        # Seules les lignes utilisées ont un fond : la fenêtre s'adapte au nombre de playlists
        for ($i = 0; $i -lt [Math]::Max(1, $script:Listes.Count); $i++) {
            $g.FillRectangle($cadre, 192, $y, 320, 32)
            $g.FillRectangle($fondLigne, 194, $y + 1, 316, 30)
            if ($script:Listes.Count -eq 0) {
                $zoneVide = New-Object System.Drawing.RectangleF(200, ($y + 6), 304, 22)
                $g.DrawString((T 'Ajouter : clic droit sur l''icône PopZik' 'To add one, right-click the PopZik icon'), $PoliceArtiste2, $Gris, $zoneVide, $Coupe)
            } else {
                $l = $script:Listes[$i]
                $rond = [System.Drawing.Brushes]::MediumOrchid
                if ($l.Service -eq 'spotify') { $rond = [System.Drawing.Brushes]::LimeGreen }
                $g.FillEllipse($rond, 204, $y + 11, 10, 10)
                $zoneNom = New-Object System.Drawing.RectangleF(222, ($y + 4), 282, 25)
                $g.DrawString($l.Nom, $PoliceTitre2, [System.Drawing.Brushes]::White, $zoneNom, $Coupe)
            }
            $y += 32
        }
        $cadre.Dispose(); $fondLigne.Dispose()
    }

    # Dessine la pochette dans un carré, en coupant ce qui dépasse
    function DessinerPochette($g, $image, $x, $y, $cote) {
        $c = [Math]::Min($image.Width, $image.Height)
        $vers = New-Object System.Drawing.Rectangle($x, $y, $cote, $cote)
        $de = New-Object System.Drawing.Rectangle([int](($image.Width - $c) / 2), [int](($image.Height - $c) / 2), $c, $c)
        $g.DrawImage($image, $vers, $de, [System.Drawing.GraphicsUnit]::Pixel)
    }

    $PoliceTitre2   = New-Object System.Drawing.Font('Segoe UI', 18, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $PoliceArtiste2 = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $PoliceNote2    = New-Object System.Drawing.Font('Segoe UI Symbol', 72, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $Centre = New-Object System.Drawing.StringFormat([System.Drawing.StringFormatFlags]::NoWrap)
    $Centre.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
    $Centre.Alignment = [System.Drawing.StringAlignment]::Center

    # Version carrée : 192 x 192, sous la version allongée
    function DessinerCarre($g, $titre, $artiste, $pochette) {
        if ($pochette) { DessinerPochette $g $pochette 0 64 192 }
        else {
            $zoneNote = New-Object System.Drawing.RectangleF(0, 70, 192, 100)
            $g.DrawString([string][char]0x266B, $PoliceNote2, $Gris, $zoneNote, $Centre)
        }
        # Dégradé sombre en bas, pour lire le texte et voir les boutons
        $zone = New-Object System.Drawing.Rectangle(0, 130, 192, 126)
        $haut = [System.Drawing.Color]::FromArgb(0, 10, 10, 14)
        $bas  = [System.Drawing.Color]::FromArgb(255, 10, 10, 14)
        $degrade = New-Object System.Drawing.Drawing2D.LinearGradientBrush($zone, $haut, $bas, [System.Drawing.Drawing2D.LinearGradientMode]::Vertical)
        $degrade.WrapMode = [System.Drawing.Drawing2D.WrapMode]::TileFlipXY
        $melange = New-Object System.Drawing.Drawing2D.Blend(3)
        $melange.Positions = [single[]]@(0, 0.4, 1)
        $melange.Factors   = [single[]]@(0, 0.8, 1)
        $degrade.Blend = $melange
        $g.FillRectangle($degrade, $zone)
        $degrade.Dispose()
        $zoneTitre   = New-Object System.Drawing.RectangleF(6, 168, 180, 25)
        $zoneArtiste = New-Object System.Drawing.RectangleF(6, 191, 180, 20)
        $clair = [System.Drawing.Brushes]::Gainsboro
        $g.DrawString($titre, $PoliceTitre2, [System.Drawing.Brushes]::White, $zoneTitre, $Centre)
        $g.DrawString($artiste, $PoliceArtiste2, $clair, $zoneArtiste, $Centre)
    }

    function Dessiner($titre, $artiste, $pochette, $lecture) {
        $bmp = New-Object System.Drawing.Bitmap(512, 256, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        try {
            $g.Clear([System.Drawing.Color]::FromArgb(255, 18, 18, 24))
            $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            if ($pochette) { DessinerPochette $g $pochette 0 0 64 }
            else { $g.DrawString([string][char]0x266B, $PoliceNote, $Gris, 14, 8) }
            $zoneTitre   = New-Object System.Drawing.RectangleF(74, 5, 368, 30)
            $zoneArtiste = New-Object System.Drawing.RectangleF(74, 34, 368, 25)
            $g.DrawString($titre, $PoliceTitre, [System.Drawing.Brushes]::White, $zoneTitre, $Coupe)
            $g.DrawString($artiste, $PoliceArtiste, $Gris, $zoneArtiste, $Coupe)
            DessinerCarre $g $titre $artiste $pochette
            DessinerListes $g
            # À droite, sur fond transparent : l'icône du bouton lecture/pause.
            # Elle montre ce que fera le clic : pause si ça joue, lecture sinon.
            $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
            $g.FillRectangle([System.Drawing.Brushes]::Transparent, 448, 0, 64, 64)
            $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            if ($lecture) {
                $g.FillRectangle([System.Drawing.Brushes]::White, 466, 14, 10, 36)
                $g.FillRectangle([System.Drawing.Brushes]::White, 484, 14, 10, 36)
            } else {
                $points = [System.Drawing.Point[]]@(
                    (New-Object System.Drawing.Point(465, 13)),
                    (New-Object System.Drawing.Point(465, 51)),
                    (New-Object System.Drawing.Point(498, 32)))
                $g.FillPolygon([System.Drawing.Brushes]::White, $points)
            }
            $g.Flush()
            return , (ConvertirTga $bmp)
        } finally { $g.Dispose(); $bmp.Dispose() }
    }

    # --- Choix du lecteur : Spotify/Deezer d'abord, sinon ce qui joue ---------
    function ChoisirSession {
        $choix = $null; $note = 0
        foreach ($s in @($Manager.GetSessions())) {
            if ($null -eq $s) { continue }
            $n = 1
            if ("$($s.SourceAppUserModelId)" -match 'spotify|deezer') { $n += 1 }
            if ("$($s.GetPlaybackInfo().PlaybackStatus)" -eq 'Playing') { $n += 2 }
            if ($n -gt $note) { $choix = $s; $note = $n }
        }
        $choix
    }

    Etape 'recherche de WoW Forever'

    # Renvoie le dossier AddOns de Forever si $racine est (ou contient) WoW
    function TrouverAddOns($racine) {
        if (-not $racine) { return $null }
        $racine = "$racine".Trim().TrimEnd('\')
        foreach ($r in @($racine, (Split-Path $racine -Parent))) {
            if ($r -and (Test-Path -LiteralPath "$r\_forever_")) { return "$r\_forever_\Interface\AddOns" }
        }
        return $null
    }
    $pistes = @()
    if (Test-Path -LiteralPath $Config) { $pistes += Get-Content -LiteralPath $Config -Encoding UTF8 -TotalCount 1 }
    $registre = Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft' -ErrorAction SilentlyContinue
    if ($registre) { $pistes += $registre.InstallPath }
    foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
        if ($d.DriveType -ne 'Fixed' -or -not $d.IsReady) { continue }
        foreach ($p in 'Program Files (x86)', 'Program Files', 'Games', 'Jeux', '') {
            $pistes += [System.IO.Path]::Combine($d.Name, $p, 'World of Warcraft')
        }
    }
    $addons = $null
    foreach ($p in $pistes) { if (-not $addons) { $addons = TrouverAddOns $p } }
    while (-not $addons) {
        $dialogue = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialogue.Description = T 'Choisis ton dossier "World of Warcraft" (celui qui contient _forever_).' 'Choose your "World of Warcraft" folder (the one that contains _forever_).'
        if ($dialogue.ShowDialog() -ne 'OK') { throw (T 'Dossier de WoW Forever introuvable.' 'WoW Forever folder not found.') }
        $addons = TrouverAddOns $dialogue.SelectedPath
    }
    [System.IO.File]::WriteAllText($Config, (Split-Path (Split-Path (Split-Path $addons))))

    # Dossier à part : une mise à jour de l'addon ne l'efface pas
    $Dossier = Join-Path $addons 'PopZik_Images'
    $Source = Join-Path $Dossier 'source.tga'
    $script:liens = @{}; $script:version = 0; $script:redessins = @()

    Etape 'creation des images'
    # --- Préparation du dossier ---------------------------------------------
    $nouveau = $false
    [void][System.IO.Directory]::CreateDirectory($Dossier)
    for ($i = 0; $i -lt $NbImages; $i++) {
        $info = New-Object System.IO.FileInfo (CheminImage $i)
        if (-not $info.Exists) { $nouveau = $true }
        if (-not $info.Exists -or $info.Length -ne $Vide.Length) {
            [System.IO.File]::WriteAllBytes($info.FullName, $Vide)
        }
    }

    Etape 'icone'
    # --- Icône près de l'horloge ----------------------------------------------
    $icone = New-Object System.Windows.Forms.NotifyIcon
    $dessin = New-Object System.Drawing.Bitmap(32, 32)
    $gi = [System.Drawing.Graphics]::FromImage($dessin)
    $gi.Clear([System.Drawing.Color]::FromArgb(255, 18, 18, 24))
    $gi.FillPolygon([System.Drawing.Brushes]::LimeGreen, [System.Drawing.Point[]]@(
        (New-Object System.Drawing.Point(9, 6)),
        (New-Object System.Drawing.Point(9, 26)),
        (New-Object System.Drawing.Point(26, 16))))
    $gi.Dispose()
    $icone.Icon = [System.Drawing.Icon]::FromHandle($dessin.GetHicon())
    $icone.Text = 'PopZik'
    $menu = New-Object System.Windows.Forms.ContextMenuStrip

    # Option à cocher : un raccourci dans le dossier Démarrage de Windows
    $raccourci = Join-Path ([Environment]::GetFolderPath('Startup')) 'PopZik.lnk'
    function CreerRaccourci {
        $lien = (New-Object -ComObject WScript.Shell).CreateShortcut($raccourci)
        $lien.TargetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'
        $lien.Arguments = '"' + (Join-Path $PSScriptRoot 'PopZik.vbs') + '"'
        $lien.WorkingDirectory = $PSScriptRoot
        $lien.Save()
    }
    # Un raccourci d'une ancienne version est remis vers ce dossier
    if (Test-Path -LiteralPath $raccourci) { CreerRaccourci }
    $auto = New-Object System.Windows.Forms.ToolStripMenuItem((T 'Lancer avec Windows' 'Start with Windows'))
    $auto.Checked = Test-Path -LiteralPath $raccourci
    $auto.add_Click({
        try {
            if (Test-Path -LiteralPath $raccourci) { Remove-Item -LiteralPath $raccourci }
            else { CreerRaccourci }
        } catch { Noter $_ }
        $auto.Checked = Test-Path -LiteralPath $raccourci
    })
    [void]$menu.Items.Add($auto)

    $ajout = $menu.Items.Add((T 'Ajouter la playlist copiée' 'Add the copied playlist'))
    $ajout.add_Click({ try { AjouterListe } catch { Noter $_ } })
    $modifier = $menu.Items.Add((T 'Modifier mes playlists' 'Edit my playlists'))
    $modifier.add_Click({
        try { CreerFichierListes; Start-Process notepad.exe -ArgumentList ('"' + $FichierListes + '"') } catch { Noter $_ }
    })

    $quitter = $menu.Items.Add((T 'Quitter PopZik' 'Quit PopZik'))
    $quitter.add_Click({ [System.Windows.Forms.Application]::Exit() })
    $icone.ContextMenuStrip = $menu
    $icone.Visible = $true

    # Ctrl+Maj+F9 / F10 / F11 (2 = Ctrl, 4 = Maj, 0x4000 = pas de répétition)
    $touches = New-Object PopZikTouches
    $ok = $true
    foreach ($t in @(@(1, 0x78), @(2, 0x79), @(3, 0x7A))) {
        if (-not $touches.Ajouter($t[0], 0x4006, $t[1])) { $ok = $false }
    }
    $message = T 'PopZik est lancé. Ctrl+Maj+F9 / F10 / F11 : précédent / pause / suivant.' 'PopZik is running. Ctrl+Shift+F9 / F10 / F11: previous / pause / next.'
    if (-not $ok) { $message = T 'PopZik est lancé, mais un raccourci est déjà pris par un autre logiciel.' 'PopZik is running, but a shortcut is already used by another program.' }
    if ($nouveau) { $message += T ' Première fois : si WoW est ouvert, ferme-le et relance-le.' ' First run: if WoW is open, close it and start it again.' }
    $icone.ShowBalloonTip(8000, 'PopZik', $message, [System.Windows.Forms.ToolTipIcon]::Info)

    # --- Boucle principale ----------------------------------------------------
    $script:derniereCle = ''
    $epoque = New-Object DateTime(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)

    # Si PopZik.ps1 est mis à jour, le compagnon redémarre tout seul
    $CheminScript = $PSCommandPath
    $dateScript = [System.IO.File]::GetLastWriteTimeUtc($CheminScript)
    $script:relancer = $false
    $script:finAttente = $null
    $script:etatMusique = ''

    $minuteur = New-Object System.Windows.Forms.Timer
    $minuteur.Interval = 250
    $minuteur.add_Tick({
        $minuteur.Stop()
        try {
            $modif = [System.IO.File]::GetLastWriteTimeUtc($CheminScript)
            if ($modif -ne $dateScript -and ([DateTime]::UtcNow - $modif).TotalSeconds -gt 3 -and (Test-Path -LiteralPath $CheminScript)) {
                $script:relancer = $true
                [System.Windows.Forms.Application]::Exit()
                return
            }

            $session = ChoisirSession

            while ($touches.Appuis.Count -gt 0) {
                $appui = $touches.Appuis.Dequeue()
                if ($null -eq $session) { continue }
                switch ($appui) {
                    1 { [void](Attendre ($session.TrySkipPreviousAsync()) ([bool])) }
                    2 { [void](Attendre ($session.TryTogglePlayPauseAsync()) ([bool])) }
                    3 { [void](Attendre ($session.TrySkipNextAsync()) ([bool])) }
                }
            }

            $titre = T 'Aucune musique' 'No music'; $artiste = T 'Lance ta musique' 'Start your music player'
            $lecture = $false; $props = $null
            if ($null -ne $session) {
                $props = Attendre ($session.TryGetMediaPropertiesAsync()) $TProps
                if ($props.Title) { $titre = $props.Title; $artiste = "$($props.Artist)" }
                $lecture = "$($session.GetPlaybackInfo().PlaybackStatus)" -eq 'Playing'
            }

            # Une playlist vient d'être ouverte : dès que la musique part, retour au jeu
            $script:etatMusique = "$lecture|$titre|$artiste"
            if ($null -ne $script:finAttente) {
                if ([DateTime]::UtcNow -gt $script:finAttente) { $script:finAttente = $null }
                elseif ($lecture -and $script:etatMusique -ne $script:avant) {
                    $script:finAttente = $null
                    $devant = Get-Process -Id ([PopZikEcran]::ProcessusDevant()) -ErrorAction SilentlyContinue
                    if ($devant -and $devant.ProcessName -match '^(spotify|deezer)') { [PopZikEcran]::RevenirAuJeu($script:fenetreJeu) }
                }
            }

            # On redessine quand quelque chose change, puis trois fois peu après :
            # la nouvelle pochette arrive souvent un peu en retard sur le titre.
            $secondes = ([DateTime]::UtcNow - $epoque).TotalSeconds
            $dateFichier = [System.IO.File]::GetLastWriteTimeUtc($FichierListes).Ticks
            $cle = "$titre|$artiste|$lecture|$dateFichier"
            $redessiner = $false
            if ($cle -ne $script:derniereCle) {
                $redessiner = $true
                $script:redessins = @(($secondes + 0.6), ($secondes + 1.5), ($secondes + 3))
            } elseif ($script:redessins.Count -gt 0 -and $secondes -ge $script:redessins[0]) {
                $redessiner = $true
                $script:redessins = @($script:redessins | Select-Object -Skip 1)
            }
            if ($redessiner) {
                $pochette = $null
                if ($props) { $pochette = LirePochette $props }
                $octets = Dessiner $titre $artiste $pochette $lecture
                if ($pochette) { $pochette.Dispose() }
                EcrireSource $octets
                $script:derniereCle = $cle
            }

            # On prépare toujours les secondes À VENIR, jamais celle que WoW lit.
            $secondes = ([DateTime]::UtcNow - $epoque).TotalSeconds
            $premiere = [long][Math]::Floor($secondes + 0.3) + 1
            for ([long]$n = $premiere; $n -lt $premiere + 5; $n++) {
                if ($script:liens[$n] -ne $script:version) { PoserImage $n }
            }
            foreach ($n in @($script:liens.Keys)) { if ($n -lt $premiere - 6) { ViderImage $n } }
        } catch { Noter $_ }
        $minuteur.Start()
    })
    $minuteur.Start()

    # Surveille les boutons du popup, 12 fois par seconde environ
    $oeil = New-Object System.Windows.Forms.Timer
    $oeil.Interval = 80
    $oeil.add_Tick({
        try {
            $clic = [PopZikEcran]::LireClic()
            if ($clic -gt 100) { OuvrirListe ($clic - 100) }
            elseif ($clic -gt 0) {
                Write-Host "  - bouton : $(@('', 'précédent', 'pause', 'suivant')[$clic])"
                $touches.Appuis.Enqueue($clic)
            }
        } catch { Noter $_ }
    })
    $oeil.Start()
    Etape 'PRET'
    [System.Windows.Forms.Application]::Run()

    # --- Fermeture propre -----------------------------------------------------
    $oeil.Stop()
    $minuteur.Stop()
    1..3 | ForEach-Object { $touches.Retirer($_) }
    $icone.Visible = $false
    $icone.Dispose()
    Get-ChildItem $Dossier -Filter *.tga | Where-Object { $_.Length -ne $Vide.Length } |
        ForEach-Object { [System.IO.File]::WriteAllBytes($_.FullName, $Vide) }
} catch {
    Noter $_
    [void][System.Windows.Forms.MessageBox]::Show("$(T 'PopZik n''a pas pu démarrer :' 'PopZik could not start:')`n`n$_", 'PopZik')
} finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
if ($script:relancer) {
    Start-Process (Join-Path $env:SystemRoot 'System32\wscript.exe') -ArgumentList ('"' + (Join-Path $PSScriptRoot 'PopZik.vbs') + '"')
}
