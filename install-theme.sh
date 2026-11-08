#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="$REPO_DIR/source/templates"
SOURCE_DIR="$REPO_DIR/source"
BUILD_DIR="$REPO_DIR/build"

DEST_DIR="$HOME/.themes"
THEME_PREFIX="ClearCrystal"
BUILD_ONLY=false
LINK_LIBADWAITA=false
UNLINK_LIBADWAITA=false
LIBADWAITA_THEME=""
LIST_ONLY=false
INSTALL_ALL=false
SCHEMES=()

STATIC_THEME_DIRS=(
    "xfwm4"
    "metacity-1"
    "cinnamon"
    "gnome-shell"
    "chrome"
)

GTK_BUILD_DIRS=(
    "gtk-2.0"
    "gtk-3.0"
    "gtk-4.0"
)

show_help() {
    cat <<EOF
Kullanım: $(basename "$0") [SEÇENEKLER] [RENK_ŞEMASI...]

ClearCrystal temasını seçilen (veya tüm) renk şemalarıyla ./build dizinine derler ve ~/.themes dizinine kurar.

Seçenekler:
  -a, --all                  Tüm renk şemalarını derle ve kur (şema belirtilmezse varsayılan)
  -s, --scheme <şema>        Belirtilen renk şemasını derle ve kur (birden fazla kez kullanılabilir)
                             Örn: colorscheme-light-debian2.sh veya kısaca light-debian2
  -b, --build-only           Sadece ./build dizinine derle, ~/.themes dizinine kopyalama
  -d, --dest <dizin>         Hedef kurulum dizini (varsayılan: $HOME/.themes)
  -n, --name <ad>            Tema adı öneki (varsayılan: ClearCrystal)
  -L, --libadwaita [tema]    ~/.config/gtk-4.0 dizinine libadwaita sembolik bağlarını oluştur
                             (Birden fazla şema kuruluyorsa bağlanacak şema/tema adı belirtilebilir;
                             tek şema kuruluyorsa otomatik olarak o şema bağlanır)
  -U, --unlink-libadwaita    ~/.config/gtk-4.0 altındaki libadwaita sembolik bağlarını kaldır
  -l, --list                 Mevcut renk şemalarını listele
  -h, --help                 Bu yardım mesajını göster

Örnekler:
  ./$(basename "$0")                                    # Tüm şemaları ./build içinde derler ve ~/.themes altına kurar
  ./$(basename "$0") --build-only                       # Tüm şemaları sadece ./build altına derler
  ./$(basename "$0") light-debian2 --libadwaita         # Sadece light-debian2 şemasını derler, kurar ve libadwaita'ya bağlar
  ./$(basename "$0") dark-ClearCrystal dark-debian      # Belirtilen şemaları derler ve kurar
EOF
}

list_schemes() {
    echo "Mevcut renk şemaları ($TEMPLATES_DIR):"
    for file in "$TEMPLATES_DIR"/colorscheme-*.sh; do
        [[ -e "$file" ]] || continue
        local base
        base="$(basename "$file")"
        local short="${base#colorscheme-}"
        short="${short%.sh}"
        printf "  - %-35s (%s)\n" "$short" "$base"
    done
}

resolve_scheme_file() {
    local input="$1"
    local base
    base="$(basename "$input")"

    if [[ -f "$TEMPLATES_DIR/$base" ]]; then
        echo "$base"
        return 0
    fi
    if [[ -f "$TEMPLATES_DIR/${base}.sh" ]]; then
        echo "${base}.sh"
        return 0
    fi
    if [[ -f "$TEMPLATES_DIR/colorscheme-${base}" ]]; then
        echo "colorscheme-${base}"
        return 0
    fi
    if [[ -f "$TEMPLATES_DIR/colorscheme-${base}.sh" ]]; then
        echo "colorscheme-${base}.sh"
        return 0
    fi

    return 1
}

detect_variant() {
    local scheme_file="$1"
    if [[ "$scheme_file" == colorscheme-dark-* ]]; then
        echo "dark"
    elif [[ "$scheme_file" == colorscheme-light-* ]]; then
        echo "light"
    else
        echo "dark"
    fi
}

get_theme_name() {
    local scheme_file="$1"
    local short="${scheme_file#colorscheme-}"
    short="${short%.sh}"

    # colorscheme-dark-ClearCrystal.sh -> ClearCrystal-dark
    # colorscheme-dark-ClearCrystal-neutral.sh -> ClearCrystal-dark-neutral
    # colorscheme-light-debian2.sh -> ClearCrystal-light-debian2
    short="${short/-ClearCrystal/}"
    echo "${THEME_PREFIX}-${short}"
}

write_index_theme() {
    local target_dir="$1"
    local theme_name="$2"
    cat > "$target_dir/index.theme" <<EOF
[Desktop Entry]
Type=X-GNOME-Metatheme
Name=$theme_name
Comment=ClearCrystal flat theme ($theme_name)
Encoding=UTF-8

[X-GNOME-Metatheme]
GtkTheme=$theme_name
MetacityTheme=$theme_name
IconTheme=Adwaita
CursorTheme=Adwaita
ButtonLayout=close,minimize,maximize:menu
EOF
}

unlink_libadwaita() {
    local gtk4_config="$HOME/.config/gtk-4.0"
    echo "Libadwaita sembolik bağları kaldırılıyor ($gtk4_config)..."
    for item in assets gtk.css gtk-dark.css; do
        if [[ -L "$gtk4_config/$item" ]]; then
            rm -f "$gtk4_config/$item"
            echo "  Kaldırıldı: $gtk4_config/$item"
        fi
    done
}

link_libadwaita() {
    local theme_dir="$1"
    local gtk4_config="$HOME/.config/gtk-4.0"

    if [[ ! -d "$theme_dir/gtk-4.0" ]]; then
        echo "Hata: '$theme_dir/gtk-4.0' bulunamadı, libadwaita bağları oluşturulamadı." >&2
        return 1
    fi

    mkdir -p "$gtk4_config"
    ln -sfn "$theme_dir/gtk-4.0/assets" "$gtk4_config/assets"
    ln -sfn "$theme_dir/gtk-4.0/gtk.css" "$gtk4_config/gtk.css"
    ln -sfn "$theme_dir/gtk-4.0/gtk-dark.css" "$gtk4_config/gtk-dark.css"

    echo "Libadwaita sembolik bağları oluşturuldu:"
    echo "  $gtk4_config/assets       -> $theme_dir/gtk-4.0/assets"
    echo "  $gtk4_config/gtk.css      -> $theme_dir/gtk-4.0/gtk.css"
    echo "  $gtk4_config/gtk-dark.css -> $theme_dir/gtk-4.0/gtk-dark.css"
}

build_and_install_scheme() {
    local scheme_file="$1"
    local variant
    variant="$(detect_variant "$scheme_file")"
    local theme_name
    theme_name="$(get_theme_name "$scheme_file")"
    local build_theme_dir="$BUILD_DIR/$theme_name"
    local target_dir="$DEST_DIR/$theme_name"

    echo "=================================================================="
    echo "Şema     : $scheme_file"
    echo "Varyant  : $variant"
    echo "Tema Adı : $theme_name"
    echo "Build    : $build_theme_dir"
    if [[ "$BUILD_ONLY" == false ]]; then
        echo "Hedef    : $target_dir"
    fi
    echo "=================================================================="

    mkdir -p "$BUILD_DIR"

    # 1. Renk şemasını build dizinine uygula
    (
        cd "$TEMPLATES_DIR"
        ./use_scheme.sh "./$scheme_file" "$BUILD_DIR"
    )

    # 2. GTK3 ve GTK4 temalarını build dizinine derle
    (
        cd "$SOURCE_DIR"
        ./compile.sh "$SOURCE_DIR" "$BUILD_DIR" "$variant"
    )

    # 3. Temayı build/<tema_adı> dizininde birleştir
    rm -rf "$build_theme_dir"
    mkdir -p "$build_theme_dir"

    for dir in "${STATIC_THEME_DIRS[@]}"; do
        if [[ -d "$SOURCE_DIR/$dir" ]]; then
            cp -a "$SOURCE_DIR/$dir" "$build_theme_dir/"
        fi
    done

    for dir in "${GTK_BUILD_DIRS[@]}"; do
        if [[ -d "$BUILD_DIR/$dir" ]]; then
            cp -a "$BUILD_DIR/$dir" "$build_theme_dir/"
        fi
    done

    write_index_theme "$build_theme_dir" "$theme_name"
    echo "Derlendi: $build_theme_dir"

    # 4. Hedef dizine kur (--build-only değilse)
    if [[ "$BUILD_ONLY" == false && "$DEST_DIR" != "$BUILD_DIR" ]]; then
        rm -rf "$target_dir"
        mkdir -p "$DEST_DIR"
        cp -a "$build_theme_dir" "$target_dir"
        echo "Kuruldu : $target_dir"
    fi
    echo
}

# Argümanları ayrıştır
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            show_help
            exit 0
            ;;
        -l|--list)
            LIST_ONLY=true
            shift
            ;;
        -a|--all)
            INSTALL_ALL=true
            shift
            ;;
        -b|--build-only)
            BUILD_ONLY=true
            shift
            ;;
        -s|--scheme)
            if [[ $# -lt 2 ]]; then
                echo "Hata: $1 için bir renk şeması adı belirtmelisiniz." >&2
                exit 1
            fi
            SCHEMES+=("$2")
            shift 2
            ;;
        -d|--dest)
            if [[ $# -lt 2 ]]; then
                echo "Hata: $1 için bir hedef dizin belirtmelisiniz." >&2
                exit 1
            fi
            DEST_DIR="$2"
            shift 2
            ;;
        -n|--name)
            if [[ $# -lt 2 ]]; then
                echo "Hata: $1 için bir tema adı öneki belirtmelisiniz." >&2
                exit 1
            fi
            THEME_PREFIX="$2"
            shift 2
            ;;
        -L|--libadwaita)
            LINK_LIBADWAITA=true
            if [[ $# -ge 2 && "$2" != -* ]]; then
                LIBADWAITA_THEME="$2"
                shift 2
            else
                shift
            fi
            ;;
        -U|--unlink-libadwaita)
            UNLINK_LIBADWAITA=true
            shift
            ;;
        -*)
            echo "Hata: Bilinmeyen seçenek: $1" >&2
            show_help
            exit 1
            ;;
        *)
            SCHEMES+=("$1")
            shift
            ;;
    esac
done

if [[ "$LIST_ONLY" == true ]]; then
    list_schemes
    exit 0
fi

if [[ "$UNLINK_LIBADWAITA" == true && ${#SCHEMES[@]} -eq 0 && "$INSTALL_ALL" == false ]]; then
    unlink_libadwaita
    exit 0
fi

if [[ "$UNLINK_LIBADWAITA" == true ]]; then
    unlink_libadwaita
fi

# Şema belirtilmediyse tüm şemaları kur
RESOLVED_SCHEMES=()
if [[ "$INSTALL_ALL" == true || ${#SCHEMES[@]} -eq 0 ]]; then
    for file in "$TEMPLATES_DIR"/colorscheme-*.sh; do
        [[ -e "$file" ]] || continue
        RESOLVED_SCHEMES+=("$(basename "$file")")
    done
else
    for s in "${SCHEMES[@]}"; do
        if resolved="$(resolve_scheme_file "$s")"; then
            RESOLVED_SCHEMES+=("$resolved")
        else
            echo "Hata: '$s' renk şeması '$TEMPLATES_DIR' içinde bulunamadı." >&2
            echo "Mevcut şemaları görmek için './$(basename "$0") --list' komutunu çalıştırın." >&2
            exit 1
        fi
    done
fi

if [[ ${#RESOLVED_SCHEMES[@]} -eq 0 ]]; then
    echo "Hata: Kurulacak renk şeması bulunamadı." >&2
    exit 1
fi

mkdir -p "$BUILD_DIR"

LAST_INSTALLED_THEME=""
for scheme_file in "${RESOLVED_SCHEMES[@]}"; do
    build_and_install_scheme "$scheme_file"
    LAST_INSTALLED_THEME="$(get_theme_name "$scheme_file")"
done

if [[ "$LINK_LIBADWAITA" == true ]]; then
    LINK_BASE_DIR="$DEST_DIR"
    if [[ "$BUILD_ONLY" == true ]]; then
        LINK_BASE_DIR="$BUILD_DIR"
    fi
    TARGET_LIBADWAITA_DIR=""
    if [[ -n "$LIBADWAITA_THEME" ]]; then
        if [[ -d "$LINK_BASE_DIR/$LIBADWAITA_THEME" ]]; then
            TARGET_LIBADWAITA_DIR="$LINK_BASE_DIR/$LIBADWAITA_THEME"
        elif resolved="$(resolve_scheme_file "$LIBADWAITA_THEME" 2>/dev/null)"; then
            TARGET_LIBADWAITA_DIR="$LINK_BASE_DIR/$(get_theme_name "$resolved")"
        else
            echo "Hata: Libadwaita için belirtilen '$LIBADWAITA_THEME' teması bulunamadı." >&2
            exit 1
        fi
    elif [[ ${#RESOLVED_SCHEMES[@]} -eq 1 ]]; then
        TARGET_LIBADWAITA_DIR="$LINK_BASE_DIR/$LAST_INSTALLED_THEME"
    else
        # Birden fazla şema kurulduysa ve özel bir şema belirtilmediyse ClearCrystal-dark veya son kurulanı bağla
        if [[ -d "$LINK_BASE_DIR/${THEME_PREFIX}-dark" ]]; then
            TARGET_LIBADWAITA_DIR="$LINK_BASE_DIR/${THEME_PREFIX}-dark"
        else
            TARGET_LIBADWAITA_DIR="$LINK_BASE_DIR/$LAST_INSTALLED_THEME"
        fi
    fi

    link_libadwaita "$TARGET_LIBADWAITA_DIR"
fi

if [[ "$BUILD_ONLY" == true ]]; then
    echo "İşlem tamamlandı! Toplam ${#RESOLVED_SCHEMES[@]} tema '$BUILD_DIR' dizinine derlendi."
else
    echo "İşlem tamamlandı! Toplam ${#RESOLVED_SCHEMES[@]} tema '$BUILD_DIR' içinde derlendi ve '$DEST_DIR' dizinine kuruldu."
fi
