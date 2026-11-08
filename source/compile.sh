#! /bin/bash

showHelp () {
    
    echo "Usage: $(basename "$0") --help | source_dir dest_dir variant | variant"
    echo "Meaning:"
    echo -e "\t --help: display help"
    echo -e "\t source_dir:  source to compile"
    echo -e "\t dest_dir: destination build directory (default: ../build)"
    echo -e "\t variant: either light or dark variant"
    echo -e "If no source and destination are specified, source is current directory and destination is ../build"
}

showErrorUsage () {
# shows an error message (paramter 1) and then calls showHelp
    echo error: $1
    showHelp
}

if [ $# -gt 3 ] || [ $# -eq 2 ]
then
	showErrorUsage "incorrect number of parameters"
    exit 1
fi

if [[ $1 == "--help"  ||  $1 == "-h"  ]]
then
	echo "Calling for help"
	showHelp
	exit 0;
fi

if [ $# -le 1 ]
then
	source_dir=.
	dest_dir=../build
else
	source_dir=$1
	dest_dir=$2
fi

if [ $# -eq 1 ]
then
	variant=$1
else
	variant=$3
fi

if [ "$variant" == "light" ]
then
	gtkthree=""
	gtkfour="light"
elif [ "$variant" == "dark" ]
then
	gtkthree="-dark"
	gtkfour="dark"
else
	showErrorUsage "invalid variant name '$variant'. Also: high contrast not yet supported."
	exit 2
fi


echo -e "\nCompiling with the following values: "
echo -e "  source: $source_dir"
echo -e "  destination: $dest_dir"
echo -e "  variant: $variant\n\n"

if [ ! -d "$source_dir" ]
then
	showErrorUsage "source directory not found"
	exit 2
fi

mkdir -p "$dest_dir/gtk3" "$dest_dir/gtk4" "$dest_dir/gtk-3.0" "$dest_dir/gtk-4.0" "$dest_dir/common"

source_abs="$(cd "$source_dir" && pwd)"
dest_abs="$(cd "$dest_dir" && pwd)"

sassc_cmd=(docker run -v "$source_abs:/src:ro" -v "$dest_abs:/build" --workdir /src --rm codycraven/sassc -I /build/common -I /src/common)

# ----------------- gtk3 -------------------------
echo "Compiling gtk3..."

if [ ! -d "$source_dir/gtk3" ]
then
	echo "Error: source directory must contain gtk3 subdirectory"
	exit 1
fi

"${sassc_cmd[@]}" -M -t compact "/src/gtk3/gtk-contained$gtkthree.scss" "/build/gtk3/gtk-new.css"

if [ $? -ne 0 ]
then
	echo "Error: sassc exited with error, aborting deployment of gtk3"
	exit 1
else
	echo "Deploying gtk3..."
	cp "$dest_dir/gtk3/gtk-new.css" "$dest_dir/gtk-3.0/gtk.css"
	ln -sfn gtk.css "$dest_dir/gtk-3.0/gtk-dark.css"
	if [ -d "$source_dir/gtk3/assets" ] && [ ! -d "$dest_dir/gtk-3.0/assets" ]; then
		cp -a "$source_dir/gtk3/assets" "$dest_dir/gtk-3.0/"
	fi
	if [ $? -ne 0 ]
	then
		echo "Deployment: error copying to destination directory."
		exit 1
	else
		echo "...done!"
	fi
fi




# ----------------- gtk4 -------------------------

echo -e "\n\n\nCompiling gtk4..."

if [ ! -d "$source_dir/gtk4" ]
then
	echo "Error: source directory must contain gtk4 subdirectory"
	exit 1
fi

"${sassc_cmd[@]}" -M -t compact "/src/gtk4/Default-$gtkfour.scss" "/build/gtk4/gtk-new.css"

if [ $? -ne 0 ]
then
	echo "Error: sassc exited with error, aborting deployment of gtk4"
	exit 1
else
	echo "Deploying gtk4..."
	cp "$dest_dir/gtk4/gtk-new.css" "$dest_dir/gtk-4.0/gtk.css"
	ln -sfn gtk.css "$dest_dir/gtk-4.0/gtk-dark.css"
	if [ -d "$source_dir/gtk4/assets" ] && [ ! -d "$dest_dir/gtk-4.0/assets" ]; then
		cp -a "$source_dir/gtk4/assets" "$dest_dir/gtk-4.0/"
	fi
	if [ $? -ne 0 ]
	then
		echo "Deployment: error copying to destination directory."
		exit 1
	else
		echo "...done!"
	fi
fi
