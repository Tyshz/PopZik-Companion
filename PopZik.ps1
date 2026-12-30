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

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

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
    // 1 = précédent, 2 = pause, 3 = suivant, 4 = aléatoire, 5 = ouvrir la musique, 100 à 120 = volume, 0 = pas de nouveau clic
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
    // Met une fenêtre devant. Windows le refuse souvent à un programme caché :
    // la réduire puis la rouvrir contourne ce refus.
    public static void MettreDevant(IntPtr h) {
        ShowWindow(h, 6);
        ShowWindow(h, 9);
        SetForegroundWindow(h);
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
            commande = c == 4 ? 1 : (c == 2 ? 2 : (c == 1 ? 3 : (c == 7 ? 4 : (c == 6 ? 5 : 0))));
        }
        // Volume : cyan puis magenta, et le niveau de 0 à 20 dans les deux suivants
        if (Couleur(0) == 3 && Couleur(1) == 5 && Couleur(4) == 6) {
            int a = Couleur(2), b = Couleur(3);
            if (a <= 7 && b <= 7 && a * 4 + b / 2 <= 20) commande = 100 + a * 4 + b / 2;
        }
        if (commande == 0) { dernier = -1; return 0; }
        int etat = commande * 10 + Couleur(3);
        if (etat == dernier) return 0;
        dernier = etat;
        return commande;
    }
}
'@
    # À part : si Windows refuse, seul le réglage du volume ne marchera pas
    try {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
// Volume d'un programme dans Windows (le même réglage que le mélangeur de volume)
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class PZEnumerateur { }
[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPZEnumerateur { [PreserveSig] int EnumAudioEndpoints(int sens, int etat, out IPZPeripheriques liste); }
[ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPZPeripheriques {
    [PreserveSig] int GetCount(out uint n);
    [PreserveSig] int Item(uint i, out IPZPeripherique p);
}
[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPZPeripherique { [PreserveSig] int Activate(ref Guid id, int contexte, IntPtr rien, [MarshalAs(UnmanagedType.IUnknown)] out object resultat); }
[ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPZSessions {
    [PreserveSig] int GetAudioSessionControl(IntPtr a, int b, IntPtr c);
    [PreserveSig] int GetSimpleAudioVolume(IntPtr a, int b, IntPtr c);
    [PreserveSig] int GetSessionEnumerator(out IPZListe liste);
}
[ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPZListe {
    [PreserveSig] int GetCount(out int n);
    [PreserveSig] int GetSession(int i, [MarshalAs(UnmanagedType.IUnknown)] out object session);
}
[ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPZControle {
    // Neuf fonctions inutiles ici, puis les deux identifiants : seul l'ordre compte
    [PreserveSig] int F1(); [PreserveSig] int F2(); [PreserveSig] int F3();
    [PreserveSig] int F4(); [PreserveSig] int F5(); [PreserveSig] int F6();
    [PreserveSig] int F7(); [PreserveSig] int F8(); [PreserveSig] int F9();
    [PreserveSig] int F10(); [PreserveSig] int F11();
    [PreserveSig] int GetProcessId(out uint id);
}
[ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPZVolume {
    [PreserveSig] int SetMasterVolume(float niveau, ref Guid origine);
    [PreserveSig] int GetMasterVolume(out float niveau);
    [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool muet, ref Guid origine);
}
public static class PopZikVolume {
    // Renvoie le nombre de sons trouvés pour ce programme (0 : il ne joue rien)
    public static int Regler(string programme, int pourcent) {
        List<uint> numeros = new List<uint>();
        foreach (System.Diagnostics.Process p in System.Diagnostics.Process.GetProcessesByName(programme)) { numeros.Add((uint)p.Id); p.Dispose(); }
        if (numeros.Count == 0) return 0;
        int trouves = 0; Guid origine = Guid.Empty;
        IPZPeripheriques sorties; uint nb;
        if (((IPZEnumerateur)(new PZEnumerateur())).EnumAudioEndpoints(0, 1, out sorties) != 0) return 0;
        sorties.GetCount(out nb);
        for (uint i = 0; i < nb; i++) {
            IPZPeripherique sortie; object o; IPZListe liste; int n;
            if (sorties.Item(i, out sortie) != 0) continue;
            Guid id = typeof(IPZSessions).GUID;
            if (sortie.Activate(ref id, 23, IntPtr.Zero, out o) != 0) continue;
            if (((IPZSessions)o).GetSessionEnumerator(out liste) != 0) continue;
            liste.GetCount(out n);
            for (int j = 0; j < n; j++) {
                object session; uint numero;
                if (liste.GetSession(j, out session) != 0) continue;
                IPZControle controle = session as IPZControle; IPZVolume volume = session as IPZVolume;
                if (controle == null || volume == null) continue;
                controle.GetProcessId(out numero);
                if (!numeros.Contains(numero)) continue;
                if (pourcent > 0) volume.SetMasterVolume(pourcent / 100f, ref origine);
                volume.SetMute(pourcent <= 0, ref origine);
                trouves++;
            }
        }
        return trouves;
    }
}
'@
    } catch { Noter "volume : $_" }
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

    # --- Spotify, Deezer ou navigateur --------------------------------------
    # Celui qui joue, sinon le dernier utilisé, sinon celui qui est installé.
    $FichierService = Join-Path $PSScriptRoot 'service.txt'
    $Navigateurs = 'chrome', 'msedge', 'firefox', 'brave', 'opera', 'vivaldi'
    function EstInstalle($service) { Test-Path "Registry::HKEY_CLASSES_ROOT\$service" }
    # Nom du programme à partir du nom donné par Windows
    function LireProgramme($application) {
        if ("$application" -match '308046B0AF4A39CB') { return 'firefox' }
        foreach ($nom in @('spotify', 'deezer') + $Navigateurs) { if ("$application" -match $nom) { return $nom } }
        return "$application" -replace '\.exe$', ''
    }
    $script:service = ''
    if (Test-Path -LiteralPath $FichierService) { $script:service = [System.IO.File]::ReadAllText($FichierService).Trim() }
    if ((@('spotify', 'deezer') + $Navigateurs) -notcontains $script:service) {
        $script:service = 'spotify'
        if (-not (EstInstalle 'spotify') -and (EstInstalle 'deezer')) { $script:service = 'deezer' }
    }
    function RetenirService($programme) {
        if ((@('spotify', 'deezer') + $Navigateurs) -notcontains $programme) { return }
        if ($programme -eq $script:service) { return }
        $script:service = $programme
        [System.IO.File]::WriteAllText($FichierService, $programme)
    }

    # Volume de l'appli qui joue, sinon de la dernière utilisée. Le jeu n'est pas touché.
    $script:programme = ''; $script:reponseVolume = '-'
    function ReglerVolume([int]$niveau) {
        $cible = $script:service
        if ($script:programme) { $cible = $script:programme }
        $script:reponseVolume = "$cible $($niveau * 5) %, trouve : $([PopZikVolume]::Regler($cible, $niveau * 5))"
    }

    function OuvrirMusique {
        $script:fenetreJeu = [PopZikEcran]::Devant()
        # On attend que la musique change (90 secondes au plus) pour revenir au jeu
        $script:avant = "$($script:etatMusique)"
        $script:finAttente = [DateTime]::UtcNow.AddSeconds(90)
        if ($Navigateurs -contains $script:service) {
            $fenetre = Get-Process -Name $script:service -ErrorAction SilentlyContinue |
                Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
            if ($fenetre) { [PopZikEcran]::MettreDevant($fenetre.MainWindowHandle) }
            else { Start-Process 'https://www.youtube.com' }
            return
        }
        $adresse = 'https://open.spotify.com'
        if ($script:service -eq 'deezer') { $adresse = 'https://www.deezer.com' }
        if (EstInstalle $script:service) {
            $adresse = 'spotify:'
            if ($script:service -eq 'deezer') { $adresse = 'deezer://' }
        }
        Start-Process $adresse
    }

    # Note de musique, 24 x 24 : verte pour Spotify, violette pour Deezer, rouge pour un navigateur
    function DessinerNote($g) {
        $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $g.FillRectangle([System.Drawing.Brushes]::Transparent, 192, 64, 24, 24)
        $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
        $couleur = [System.Drawing.Color]::FromArgb(255, 60, 235, 110)
        if ($script:service -eq 'deezer') { $couleur = [System.Drawing.Color]::FromArgb(255, 200, 120, 255) }
        if ($Navigateurs -contains $script:service) { $couleur = [System.Drawing.Color]::FromArgb(255, 255, 85, 85) }
        $pinceau = New-Object System.Drawing.SolidBrush($couleur)
        $g.FillEllipse($pinceau, 194, 79, 8, 6)
        $g.FillEllipse($pinceau, 205, 77, 8, 6)
        $g.FillRectangle($pinceau, 200, 69, 2, 13)
        $g.FillRectangle($pinceau, 211, 67, 2, 13)
        $barre = [System.Drawing.Point[]]@(
            (New-Object System.Drawing.Point(200, 68)),
            (New-Object System.Drawing.Point(213, 66)),
            (New-Object System.Drawing.Point(213, 71)),
            (New-Object System.Drawing.Point(200, 73)))
        $g.FillPolygon($pinceau, $barre)
        $pinceau.Dispose()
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

    # Flèches croisées en vert : aléatoire. Flèches droites : dans l'ordre.
    # Très pâles : le lecteur ne permet pas de changer.
    function DessinerOrdre($g, $ordre) {
        $couleur = [System.Drawing.Color]::White
        if ($ordre -eq 'aleatoire') { $couleur = [System.Drawing.Color]::FromArgb(255, 60, 235, 110) }
        elseif ($ordre -eq 'absent') { $couleur = [System.Drawing.Color]::FromArgb(70, 255, 255, 255) }
        $stylo = New-Object System.Drawing.Pen($couleur, 2)
        $chemins = @(@(490, 7, 508, 7), @(490, 17, 508, 17))
        if ($ordre -eq 'aleatoire') { $chemins = @(@(490, 7, 494, 7, 502, 17, 508, 17), @(490, 17, 494, 17, 502, 7, 508, 7)) }
        $chemins += , @(505, 3, 509, 7, 505, 11)
        $chemins += , @(505, 13, 509, 17, 505, 21)
        foreach ($c in $chemins) {
            $points = New-Object 'System.Drawing.Point[]' ($c.Count / 2)
            for ($i = 0; $i -lt $points.Length; $i++) { $points[$i] = New-Object System.Drawing.Point($c[2 * $i], $c[2 * $i + 1]) }
            $g.DrawLines($stylo, $points)
        }
        $stylo.Dispose()
    }

    function Dessiner($titre, $artiste, $pochette, $lecture, $ordre) {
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
            # À droite, sur fond transparent : l'icône du bouton lecture/pause.
            # Elle montre ce que fera le clic : pause si ça joue, lecture sinon.
            $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
            $g.FillRectangle([System.Drawing.Brushes]::Transparent, 448, 0, 64, 64)
            $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            if ($lecture) {
                $g.FillRectangle([System.Drawing.Brushes]::White, 454, 4, 10, 36)
                $g.FillRectangle([System.Drawing.Brushes]::White, 472, 4, 10, 36)
            } else {
                $points = [System.Drawing.Point[]]@(
                    (New-Object System.Drawing.Point(453, 3)),
                    (New-Object System.Drawing.Point(453, 41)),
                    (New-Object System.Drawing.Point(486, 22)))
                $g.FillPolygon([System.Drawing.Brushes]::White, $points)
            }
            DessinerOrdre $g $ordre
            DessinerNote $g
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
            # En pause, on reste sur le dernier utilisé : « lecture » relance le bon
            elseif ((LireProgramme $s.SourceAppUserModelId) -eq $script:service) { $n += 1.5 }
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
    $script:infoLecteur = ''; $script:reponseOrdre = '-'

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
                    4 {
                        $actif = $session.GetPlaybackInfo().IsShuffleActive -eq $true
                        $script:reponseOrdre = Attendre ($session.TryChangeShuffleActiveAsync(-not $actif)) ([bool])
                    }
                }
            }

            $titre = T 'Aucune musique' 'No music'; $artiste = T 'Lance ta musique' 'Start your music player'
            $lecture = $false; $props = $null; $ordre = 'absent'
            if ($null -ne $session) {
                $props = Attendre ($session.TryGetMediaPropertiesAsync()) $TProps
                if ($props.Title) { $titre = $props.Title; $artiste = "$($props.Artist)" }
                $script:programme = LireProgramme $session.SourceAppUserModelId
                RetenirService $script:programme
                $infos = $session.GetPlaybackInfo()
                $lecture = "$($infos.PlaybackStatus)" -eq 'Playing'
                if ($infos.IsShuffleActive -eq $true) { $ordre = 'aleatoire' }
                elseif ($infos.Controls.IsShuffleEnabled) { $ordre = 'suite' }
                # Pour comprendre un problème : ce que le lecteur permet
                $ceLecteur = "$($session.SourceAppUserModelId) ; aleatoire possible : $($infos.Controls.IsShuffleEnabled) ; actif : $($infos.IsShuffleActive) ; reponse au clic : $($script:reponseOrdre) ; volume : $($script:reponseVolume)"
                if ($ceLecteur -ne $script:infoLecteur) {
                    $script:infoLecteur = $ceLecteur
                    [System.IO.File]::WriteAllText((Join-Path $PSScriptRoot 'lecteur.txt'), $ceLecteur)
                }
            }

            # L'appli vient d'être ouverte : dès que la musique change, retour au jeu
            $script:etatMusique = "$lecture|$titre|$artiste"
            if ($null -ne $script:finAttente) {
                if ([DateTime]::UtcNow -gt $script:finAttente) { $script:finAttente = $null }
                elseif ($lecture -and $script:etatMusique -ne $script:avant) {
                    $script:finAttente = $null
                    $devant = Get-Process -Id ([PopZikEcran]::ProcessusDevant()) -ErrorAction SilentlyContinue
                    if ($devant -and ($devant.ProcessName -match '^(spotify|deezer)' -or $Navigateurs -contains $devant.ProcessName)) { [PopZikEcran]::RevenirAuJeu($script:fenetreJeu) }
                }
            }

            # On redessine quand quelque chose change, puis trois fois peu après :
            # la nouvelle pochette arrive souvent un peu en retard sur le titre.
            $secondes = ([DateTime]::UtcNow - $epoque).TotalSeconds
            $cle = "$titre|$artiste|$lecture|$ordre|$($script:service)"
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
                $octets = Dessiner $titre $artiste $pochette $lecture $ordre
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
            if ($clic -ge 100) { ReglerVolume ($clic - 100) }
            elseif ($clic -eq 5) { OuvrirMusique }
            elseif ($clic -gt 0) {
                Write-Host "  - bouton : $(@('', 'précédent', 'pause', 'suivant', 'aléatoire')[$clic])"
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
