#!/bin/bash
# shellcheck disable=SC1090,SC2086,SC2034,SC1091,SC2027,SC2206,SC2002

# December 7, 2026
# Added OpenResty socket_cloexec patch - required for ngx.pipe (to run non-blocking system commands from Lua)
# https://claude.ai/chat/2e842d2f-6727-49dc-b9f1-dea78f4898e5
# URL...............:
# Direct URL........:

# November 20, 2026
# Derived from......:                https://github.com/MaximeMichaud/nginx-autoinstall/tree/959d570777f82c13b83515c1160bbc879d575a98
# Derived direct URL: https://raw.githubusercontent.com/MaximeMichaud/nginx-autoinstall/959d570777f82c13b83515c1160bbc879d575a98/nginx-autoinstall.sh
# URL...............:                      https://github.com/pksml85/nginx-autoinstall/tree/3ec5267a15d49afc7fa847da81170920c35a792c
# Direct URL........:       https://raw.githubusercontent.com/pksml85/nginx-autoinstall/3ec5267a15d49afc7fa847da81170920c35a792c/nginx-autoinstall.sh


# Fixed failed build: https://claude.ai/chat/290a155a-55e1-46aa-9af4-9024f420539d
# Info..............: https://claude.ai/chat/8f483a34-2a5e-499a-bd66-1e5bd109d678
# Need for upgrade..: https://claude.ai/chat/367b7a3b-eea3-4bd6-b2d1-d0e274e07f5c

if [[ $EUID -ne 0 ]]; then
	echo -e "Sorry, you need to run this as root"
	exit 1
fi

# Check Ubuntu/Debian version compatibility
if [[ -f /etc/os-release ]]; then
	. /etc/os-release
	if [[ "$ID" == "ubuntu" ]]; then
		VERSION_ID_MAJOR=$(echo "$VERSION_ID" | cut -d. -f1)
		if [[ $VERSION_ID_MAJOR -lt 22 ]]; then
			echo "Error: Ubuntu 22.04 or later is required. You are running Ubuntu $VERSION_ID"
			echo "Ubuntu 20.04 has reached end of standard support. Please upgrade to Ubuntu 22.04 LTS or later."
			exit 1
		fi
	elif [[ "$ID" == "debian" ]]; then
		if [[ $VERSION_ID -lt 11 ]]; then
			echo "Error: Debian 11 or later is required. You are running Debian $VERSION_ID"
			exit 1
		fi
	else
		echo "Warning: This script is only tested on Ubuntu 22.04+ and Debian 11+"
		read -rp "Do you want to continue anyway? [y/n]: " -e -i n CONTINUE_ANYWAY
		if [[ $CONTINUE_ANYWAY != "y" ]]; then
			exit 1
		fi
	fi
fi

# Define versions
NGINX_MAINLINE_VER=${NGINX_MAINLINE_VER:-1.31.9}
NGINX_STABLE_VER=${NGINX_STABLE_VER:-1.30.7}
LIBRESSL_VER=${LIBRESSL_VER:-4.4.1}
OPENSSL_VER=${OPENSSL_VER:-4.1.0}
NPS_VER=${NPS_VER:-1.13.35.2}
HEADERMOD_VER=${HEADERMOD_VER:-0.42}
LIBMAXMINDDB_VER=${LIBMAXMINDDB_VER:-1.14.1}
GEOIP2_VER=${GEOIP2_VER:-3.4}
LUA_JIT_VER=${LUA_JIT_VER:-2.1-20261117}
LUA_NGINX_VER=${LUA_NGINX_VER:-0.10.31}
LUA_RESTYCORE_VER=${LUA_RESTYCORE_VER:-0.1.34rc3}  # must match LUA_NGINX_VER: resty-core checks for an exact lua-nginx-module version (0.1.34 = 0.10.31)
LUA_RESTYLRUCACHE_VER=${LUA_RESTYLRUCACHE_VER:-0.15}
NGINX_DEV_KIT=${NGINX_DEV_KIT:-0.3.4}
HTTPREDIS_VER=${HTTPREDIS_VER:-0.4.2}
NGXECHO_VER=${NGXECHO_VER:-0.66}
ZLIBNG_VER=${ZLIBNG_VER:-2.3.3}
PCRE2_VER=${PCRE2_VER:-10.49}

####### My additions
AUTHPAM_VER=${AUTHPAM_VER:-1.5.5}
####### END My additions

# Define options
NGINX_OPTIONS=${NGINX_OPTIONS:-"
	--prefix=/etc/nginx \
	--sbin-path=/usr/sbin/nginx \
	--conf-path=/etc/nginx/nginx.conf \
	--error-log-path=/var/log/nginx/error.log \
	--http-log-path=/var/log/nginx/access.log \
	--pid-path=/var/run/nginx.pid \
	--lock-path=/var/run/nginx.lock \
	--http-client-body-temp-path=/var/cache/nginx/client_temp \
	--http-proxy-temp-path=/var/cache/nginx/proxy_temp \
	--http-fastcgi-temp-path=/var/cache/nginx/fastcgi_temp \
	--user=nginx \
	--group=nginx \
	--with-cc-opt=-Wno-deprecated-declarations \
	--with-cc-opt=-Wno-ignored-qualifiers"}

####### My additions: removed --with-cc-opt=-O2 \ after --group

# Define modules
NGINX_MODULES=${NGINX_MODULES:-"--with-threads \
	--with-file-aio \
	--with-poll_module \
	--with-select_module \
	--with-http_ssl_module \
	--with-http_v2_module \
	--with-http_mp4_module \
	--with-http_auth_request_module \
	--with-http_slice_module \
	--with-http_stub_status_module \
	--with-http_realip_module \
	--with-http_sub_module \
	--with-http_degradation_module \
	--with-http_secure_link_module \
    --with-compat \
    --with-debug \
    --with-pcre-jit \
    --with-stream_ssl_module \
    --with-stream_ssl_preread_module \
    --with-stream_realip_module \
    --with-stream \
    --with-stream_geoip_module \
    --with-http_image_filter_module \
    --with-http_addition_module \
    --with-http_gzip_static_module \
    --with-http_gunzip_module \
    --with-http_flv_module \

    --with-http_perl_module \
    --with-http_xslt_module"}

####### My additions: --with-compat to the end of module list above


# Define installation parameters for headless install (fallback if unspecified)
if [[ $HEADLESS == "y" ]]; then
	# Define options
	OPTION=${OPTION:-1}
	NGINX_VER=${NGINX_VER:-1}
	PAGESPEED=${PAGESPEED:-n}
	BROTLI=${BROTLI:-n}
	HEADERMOD=${HEADERMOD:-n}
	GEOIP=${GEOIP:-n}
	GEOIP2_ACCOUNT_ID=${GEOIP2_ACCOUNT_ID:-}
	GEOIP2_LICENSE_KEY=${GEOIP2_LICENSE_KEY:-}
	FANCYINDEX=${FANCYINDEX:-n}
	CACHEPURGE=${CACHEPURGE:-n}
	SUBFILTER=${SUBFILTER:-n}
	LUA=${LUA:-n}
	WEBDAV=${WEBDAV:-n}
	VTS=${VTS:-n}
	RTMP=${RTMP:-n}
	TESTCOOKIE=${TESTCOOKIE:-n}
	HTTP3=${HTTP3:-n}
	MODSEC=${MODSEC:-n}
	REDIS2=${REDIS2:-n}
	HTTPREDIS=${HTTPREDIS:-n}
	SRCACHE=${SRCACHE:-n}
	SETMISC=${SETMISC:-n}
	NGXECHO=${NGXECHO:-n}
	ZLIBNG=${ZLIBNG:-n}
	PCRE2=${PCRE2:-n}
	NGXWAF=${NGXWAF:-n}
	HPACK=${HPACK:-n}
	SSL=${SSL:-1}
    AUTHPAM=${AUTHPAM:-n}
    USFAIR=${USFAIR:-n}
	RM_CONF=${RM_CONF:-y}
	RM_LOGS=${RM_LOGS:-y}
	RESTART_NGINX=${RESTART_NGINX:-y}
fi

####### My additions: AUTHPAM and USFAIR above

# Clean screen before launching menu
if [[ $HEADLESS == "n" ]]; then
	clear
fi

if [[ $HEADLESS != "y" ]]; then
	echo ""
	echo "Welcome to the nginx-autoinstall script."
	echo ""
	echo "What do you want to do?"
	echo "   1) Install or update Nginx"
	echo "   2) Uninstall Nginx"
	echo "   3) Update the script"
	echo "   4) Install Bad Bot Blocker"
	echo "   5) Exit"
	echo ""
	while [[ $OPTION != "1" && $OPTION != "2" && $OPTION != "3" && $OPTION != "4" && $OPTION != "5" ]]; do
		read -rp "Select an option [1-5]: " -e -i 1 OPTION
	done
fi

case $OPTION in
1)
	if [[ $HEADLESS != "y" ]]; then
		echo ""
		echo "This script will install Nginx with some optional modules."
		echo ""
		echo "Do you want to install Nginx stable or mainline?"
		echo "   1) Stable $NGINX_STABLE_VER"
		echo "   2) Mainline $NGINX_MAINLINE_VER"
		echo ""
		while [[ $NGINX_VER != "1" && $NGINX_VER != "2" && $NGINX_VER != "STABLE" && $NGINX_VER != "MAINLINE" ]]; do
			read -rp "Select an option [1-2]: " -e -i 2 NGINX_VER
		done
	fi
	case $NGINX_VER in
	1 | STABLE)
		NGINX_VER=$NGINX_STABLE_VER
		;;
	2 | MAINLINE)
		NGINX_VER=$NGINX_MAINLINE_VER
		;;
	*)
		echo "NGINX_VER unspecified, fallback to stable $NGINX_STABLE_VER"
		NGINX_VER=$NGINX_STABLE_VER
		;;
	esac
	if [[ $HEADLESS != "y" ]]; then
		echo ""
		echo "Please tell me which modules you want to install."
		echo "If you select none, Nginx will be installed with its default modules."
		echo ""
		echo "Modules to install :"
		while [[ $HTTP3 != "y" && $HTTP3 != "n" ]]; do
			read -rp "       HTTP/3 (native nginx module) [y/n]: " -e -i y HTTP3
		done
		while [[ $TLSDYN != "y" && $TLSDYN != "n" ]]; do
			read -rp "       Cloudflare's TLS Dynamic Record Resizing patch [y/n]: " -e -i y TLSDYN
		done
		while [[ $HPACK != "y" && $HPACK != "n" ]]; do
			read -rp "       Cloudflare's full HPACK encoding patch [y/n]: " -e -i n HPACK
		done
		while [[ $PAGESPEED != "y" && $PAGESPEED != "n" ]]; do
			read -rp "       PageSpeed $NPS_VER [y/n]: " -e -i n PAGESPEED
		done
		while [[ $BROTLI != "y" && $BROTLI != "n" ]]; do
			read -rp "       Brotli [y/n]: " -e -i y BROTLI
		done
		while [[ $HEADERMOD != "y" && $HEADERMOD != "n" ]]; do
			read -rp "       Headers More $HEADERMOD_VER [y/n]: " -e -i y HEADERMOD
		done
		while [[ $GEOIP != "y" && $GEOIP != "n" ]]; do
			read -rp "       GeoIP [y/n]: " -e -i y GEOIP
		done
		while [[ $FANCYINDEX != "y" && $FANCYINDEX != "n" ]]; do
			read -rp "       Fancy index [y/n]: " -e -i y FANCYINDEX
		done
		while [[ $CACHEPURGE != "y" && $CACHEPURGE != "n" ]]; do
			read -rp "       ngx_cache_purge [y/n]: " -e -i y CACHEPURGE
		done
		while [[ $SUBFILTER != "y" && $SUBFILTER != "n" ]]; do
			read -rp "       nginx_substitutions_filter [y/n]: " -e -i y SUBFILTER
		done
		while [[ $LUA != "y" && $LUA != "n" ]]; do
			read -rp "       ngx_http_lua_module [y/n]: " -e -i y LUA
		done
		while [[ $WEBDAV != "y" && $WEBDAV != "n" ]]; do
			read -rp "       nginx WebDAV [y/n]: " -e -i y WEBDAV
		done
		while [[ $VTS != "y" && $VTS != "n" ]]; do
			read -rp "       nginx VTS [y/n]: " -e -i y VTS
		done
		while [[ $RTMP != "y" && $RTMP != "n" ]]; do
			read -rp "       nginx RTMP [y/n]: " -e -i y RTMP
		done
		while [[ $TESTCOOKIE != "y" && $TESTCOOKIE != "n" ]]; do
			read -rp "       nginx testcookie [y/n]: " -e -i y TESTCOOKIE
		done
		while [[ $MODSEC != "y" && $MODSEC != "n" ]]; do
			read -rp "       nginx ModSecurity [y/n]: " -e -i n MODSEC
		done
		if [[ $MODSEC == 'y' ]]; then
			read -rp "       Enable nginx ModSecurity? [y/n]: " -e -i n MODSEC_ENABLE
		fi
		while [[ $REDIS2 != "y" && $REDIS2 != "n" ]]; do
			read -rp "       redis2-nginx-module [y/n]: " -e -i n REDIS2
		done
		while [[ $HTTPREDIS != "y" && $HTTPREDIS != "n" ]]; do
			read -rp "       HttpRedisModule [y/n]: " -e -i n HTTPREDIS
		done
		while [[ $SRCACHE != "y" && $SRCACHE != "n" ]]; do
			read -rp "       srcache-nginx-module [y/n]: " -e -i n SRCACHE
		done
		while [[ $SETMISC != "y" && $SETMISC != "n" ]]; do
			read -rp "       set-misc-nginx-module [y/n]: " -e -i y SETMISC
		done
		while [[ $NGXECHO != "y" && $NGXECHO != "n" ]]; do
			read -rp "       echo-nginx-module [y/n]: " -e -i y NGXECHO
		done
		while [[ $ZLIBNG != "y" && $ZLIBNG != "n" ]]; do
			read -rp "       zlib-ng [y/n]: " -e -i y ZLIBNG
		done
		while [[ $PCRE2 != "y" && $PCRE2 != "n" ]]; do
			read -rp "       pcre2 [y/n]: " -e -i y PCRE2
		done
		while [[ $NGXWAF != "y" && $NGXWAF != "n" ]]; do
			read -rp "       ngx_waf [y/n]: " -e -i n NGXWAF
		done

####### My additions

                while [[ $AUTHPAM != "y" && $AUTHPAM != "n" ]]; do
                        read -rp "       auth-pam-module [y/n]: " -e -i y AUTHPAM
                done

                while [[ $USFAIR != "y" && $USFAIR != "n" ]]; do
                        read -rp "       upstream-fair-module [y/n]: " -e -i y USFAIR
                done

####### END My additions

####### My additions: auto-selections above (the "-e -i y" args above)

		if [[ $GEOIP = 'y' ]]; then
			# - Ask for a Maxmind user id and license key if headless=n
                                read -rp "       Enter your Maxmind account id: " -e GEOIP2_ACCOUNT_ID
                                read -rp "       Enter your Maxmind license key: " -e GEOIP2_LICENSE_KEY
		fi

		if true; then
			echo ""
			echo "Choose your OpenSSL implementation:"
			echo "   1) System's OpenSSL ($(openssl version | cut -c9-14))"
			echo "   2) OpenSSL $OPENSSL_VER from source"
			echo "   3) LibreSSL $LIBRESSL_VER from source "
			echo ""
			while [[ $SSL != "1" && $SSL != "2" && $SSL != "3" ]]; do
				read -rp "Select an option [1-3]: " -e -i 1 SSL
			done
		fi
	fi
	if true; then
		case $SSL in
		1 | SYSTEM) ;;

		2 | OPENSSL)
			OPENSSL=y
			;;
		3 | LIBRESSL)
			LIBRESSL=y
			;;
		*)
			echo "SSL unspecified, fallback to system's OpenSSL ($(openssl version | cut -c9-14))"
			;;
		esac
	fi
	if [[ $HEADLESS != "y" ]]; then
		echo ""
		read -n1 -r -p "Nginx is ready to be installed, press any key to continue..."
		echo ""
	fi

	# Cleanup
	# The directory should be deleted at the end of the script, but in case it fails
	rm -r /usr/local/src/nginx/ >>/dev/null 2>&1
	mkdir -p /usr/local/src/nginx/modules

	# Dependencies
	apt-get update
	# Debian 13+ dropped the legacy PCRE (libpcre3) packages, PCRE2 is used instead
	PCRE_PACKAGES="libpcre2-dev"
	if [[ -n $(apt-cache madison libpcre3-dev 2>/dev/null) ]]; then
		PCRE_PACKAGES="libpcre3 libpcre3-dev $PCRE_PACKAGES"
	fi
	apt-get install -y build-essential ca-certificates wget curl $PCRE_PACKAGES autoconf unzip automake libtool tar git libssl-dev zlib1g-dev uuid-dev lsb-release libxml2-dev libxslt1-dev cmake

####### My additions
        # libgd-dev is for the image filter module / libgeoip-dev is for the GeoIP module / libpam0g-dev is for the auth-pam module / libperl-dev is for ???
        apt-get install -y libgd-dev libgeoip-dev libpam0g-dev libperl-dev
####### END My additions

	if [[ $MODSEC == 'y' ]]; then
		# On distros that still ship the legacy PCRE, ModSecurity needs libpcre++
		# https://github.com/owasp-modsecurity/ModSecurity/issues/2750
		# On Debian 13+ the legacy PCRE is gone and ModSecurity builds against PCRE2
		if [[ -n $(apt-cache madison libpcre3-dev 2>/dev/null) ]]; then
			wget http://ftp.de.debian.org/debian/pool/main/libp/libpcre++/libpcre++-dev_0.9.5-6.1+b11_amd64.deb
			wget http://ftp.de.debian.org/debian/pool/main/libp/libpcre++/libpcre++0v5_0.9.5-6.1+b11_amd64.deb
			apt install -y ./libpcre++0v5_0.9.5-6.1+b11_amd64.deb ./libpcre++-dev_0.9.5-6.1+b11_amd64.deb
			rm libpcre*.deb
		fi

		apt-get install -y apt-utils libcurl4-openssl-dev libgeoip-dev liblmdb-dev libyajl-dev pkgconf libpcre2-dev pcre2-utils libmaxminddb-dev
	fi

	if [[ $GEOIP == 'y' ]]; then
		if [[ -f /etc/apt/sources.list.d/debian.sources ]]; then
			# Debian 12+ deb822 format
			if grep -q "^Components:.*contrib" /etc/apt/sources.list.d/debian.sources; then
				echo "contrib already in debian.sources... Skipping"
			else
				sed -i "/^Components:/ s/$/ contrib/" /etc/apt/sources.list.d/debian.sources
			fi
		elif [[ -f /etc/apt/sources.list ]]; then
			if grep -q "main contrib" /etc/apt/sources.list; then
				echo "main contrib already in sources.list... Skipping"
			else
				sed -i "s/main/main contrib/g" /etc/apt/sources.list
			fi
		fi
		apt-get update
		apt-get install -y geoipupdate pkg-config
	fi

	if [[ $NGXWAF == 'y' ]]; then
		apt-get install -y flex bison python3
	fi

	# PageSpeed
	if [[ $PAGESPEED == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/pagespeed/ngx_pagespeed/archive/v${NPS_VER}-stable.zip
		unzip v${NPS_VER}-stable.zip
		cd incubator-pagespeed-ngx-${NPS_VER}-stable || exit 1
		psol_url=https://dl.google.com/dl/page-speed/psol/${NPS_VER}.tar.gz
		[ -e scripts/format_binary_url.sh ] && psol_url=$(scripts/format_binary_url.sh PSOL_BINARY_URL)
		wget "${psol_url}"
		tar -xzvf "$(basename "${psol_url}")"
		wget https://raw.githubusercontent.com/apache/incubator-pagespeed-ngx/master/src/ngx_pagespeed.cc -O ../incubator-pagespeed-ngx-${NPS_VER}-stable/src/ngx_pagespeed.cc
	fi

	#Brotli
	if [[ $BROTLI == 'y' ]]; then
	  cd /usr/local/src/nginx/modules || exit 1
		git clone https://github.com/google/ngx_brotli
		cd ngx_brotli || exit 1
		git submodule update --init
		cd ..
		cd ngx_brotli/deps/brotli || exit
    mkdir out && cd out || exit
    cmake -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DCMAKE_C_FLAGS="-Ofast -m64 -march=native -mtune=native -flto -funroll-loops -ffunction-sections -fdata-sections -Wl,--gc-sections" -DCMAKE_CXX_FLAGS="-Ofast -m64 -march=native -mtune=native -flto -funroll-loops -ffunction-sections -fdata-sections -Wl,--gc-sections" -DCMAKE_INSTALL_PREFIX=./installed ..
    cmake --build . --config Release --target brotlienc
	fi

	# More Headers
	if [[ $HEADERMOD == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		git clone --depth 1 --branch "v${HEADERMOD_VER}" https://github.com/openresty/headers-more-nginx-module || exit 1
	fi

	# GeoIP
	if [[ $GEOIP == 'y' ]]; then
			cd /usr/local/src/nginx/modules || exit 1
			# install libmaxminddb
			wget https://github.com/maxmind/libmaxminddb/releases/download/${LIBMAXMINDDB_VER}/libmaxminddb-${LIBMAXMINDDB_VER}.tar.gz
			tar xaf libmaxminddb-${LIBMAXMINDDB_VER}.tar.gz
			cd libmaxminddb-${LIBMAXMINDDB_VER}/ || exit 1
			./configure
			make -j "$(nproc)"
			make install
			ldconfig

			cd ../ || exit 1
			wget https://github.com/leev/ngx_http_geoip2_module/archive/${GEOIP2_VER}.tar.gz
			tar xaf ${GEOIP2_VER}.tar.gz

			mkdir geoip-db
			cd geoip-db || exit 1
			# - Download GeoLite2 databases using license key
			# - Apply the correct, dated filename inside the checksum file to each download instead of a generic filename
			# - Perform all checksums
			GEOIP2_URLS=( \
			"https://download.maxmind.com/app/geoip_download?edition_id=GeoLite2-ASN&license_key="$GEOIP2_LICENSE_KEY"&suffix=tar.gz" \
			"https://download.maxmind.com/app/geoip_download?edition_id=GeoLite2-City&license_key="$GEOIP2_LICENSE_KEY"&suffix=tar.gz" \
			"https://download.maxmind.com/app/geoip_download?edition_id=GeoLite2-Country&license_key="$GEOIP2_LICENSE_KEY"&suffix=tar.gz" \
			)
			if [[ ! -d /opt/geoip ]]; then
				for GEOIP2_URL in "${GEOIP2_URLS[@]}"; do
					echo "=== FETCHING ==="
					echo $GEOIP2_URL
					wget -O sha256 "$GEOIP2_URL.sha256"
					GEOIP2_FILENAME=$(cat sha256 | awk '{print $2}')
					mv sha256 "$GEOIP2_FILENAME.sha256"
					wget -O "$GEOIP2_FILENAME" "$GEOIP2_URL"
					echo "=== CHECKSUM ==="
					sha256sum -c "$GEOIP2_FILENAME.sha256"
				done
				tar -xf GeoLite2-ASN_*.tar.gz
				tar -xf GeoLite2-City_*.tar.gz
				tar -xf GeoLite2-Country_*.tar.gz
				mkdir /opt/geoip
				cd GeoLite2-ASN_*/ || exit 1
				mv GeoLite2-ASN.mmdb /opt/geoip/
				cd ../ || exit 1
				cd GeoLite2-City_*/ || exit 1
				mv GeoLite2-City.mmdb /opt/geoip/
				cd ../ || exit 1
				cd GeoLite2-Country_*/ || exit 1
				mv GeoLite2-Country.mmdb /opt/geoip/
			else
				echo -e "GeoLite2 database files exists... Skipping download"
			fi
			# Download GeoIP.conf for use with geoipupdate
			if [[ ! -f /usr/local/etc/GeoIP.conf ]]; then
				cd /usr/local/etc || exit 1
				wget https://raw.githubusercontent.com/pksml85/nginx-autoinstall/master/conf/GeoIP.conf
				sed -i "s/YOUR_ACCOUNT_ID_HERE/${GEOIP2_ACCOUNT_ID}/g" GeoIP.conf
				sed -i "s/YOUR_LICENSE_KEY_HERE/${GEOIP2_LICENSE_KEY}/g" GeoIP.conf
			else
				echo -e "GeoIP.conf file exists... Skipping"
			fi
			if [[ ! -f /etc/cron.d/geoipupdate ]]; then
				# Install crontab to run twice a week
				echo -e "40 23 * * 6,3 /usr/local/bin/geoipupdate" > /etc/cron.d/geoipupdate
			else
				echo -e "geoipupdate crontab file exists... Skipping"
			fi
		fi

	# Cache Purge
	if [[ $CACHEPURGE == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		git clone --depth 1 https://github.com/FRiCKLE/ngx_cache_purge
	fi

	# Nginx Substitutions Filter
	if [[ $SUBFILTER == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		git clone https://github.com/yaoweibin/ngx_http_substitutions_filter_module
	fi

	# Lua
	if [[ $LUA == 'y' ]]; then
		# LuaJIT download
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/openresty/luajit2/archive/v${LUA_JIT_VER}.tar.gz
		tar xaf v${LUA_JIT_VER}.tar.gz
		cd luajit2-${LUA_JIT_VER} || exit 1
		make -j "$(nproc)"
		make install

		# ngx_devel_kit download
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/simplresty/ngx_devel_kit/archive/v${NGINX_DEV_KIT}.tar.gz
		tar xaf v${NGINX_DEV_KIT}.tar.gz

		# lua-nginx-module download
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/openresty/lua-nginx-module/archive/v${LUA_NGINX_VER}.tar.gz
		tar xaf v${LUA_NGINX_VER}.tar.gz

		# lua-resty-core download
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/openresty/lua-resty-core/archive/v${LUA_RESTYCORE_VER}.tar.gz
		tar xaf v${LUA_RESTYCORE_VER}.tar.gz
		# installed after nginx is built (see below), so a failed build
		# doesn't leave Lua libs that are newer than the running binary

		# lua-resty-lrucache download
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/openresty/lua-resty-lrucache/archive/v${LUA_RESTYLRUCACHE_VER}.tar.gz
		tar xaf v${LUA_RESTYLRUCACHE_VER}.tar.gz
	fi

	# LibreSSL
	if [[ $LIBRESSL == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		mkdir libressl-${LIBRESSL_VER}
		cd libressl-${LIBRESSL_VER} || exit 1
		wget -qO- http://ftp.openbsd.org/pub/OpenBSD/LibreSSL/libressl-${LIBRESSL_VER}.tar.gz | tar xz --strip 1

		./configure \
			LDFLAGS=-lrt \
			CFLAGS=-fstack-protector-strong \
			--prefix=/usr/local/src/nginx/modules/libressl-${LIBRESSL_VER}/.openssl/ \
			--enable-shared=no

		make install-strip -j "$(nproc)"
	fi

	# OpenSSL
	if [[ $OPENSSL == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		wget https://www.openssl.org/source/openssl-${OPENSSL_VER}.tar.gz
		tar xaf openssl-${OPENSSL_VER}.tar.gz
		cd openssl-${OPENSSL_VER} || exit 1

		./config
	fi

	# ModSecurity
	if [[ $MODSEC == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		git clone --depth 1 -b v3/master --single-branch https://github.com/SpiderLabs/ModSecurity
		cd ModSecurity || exit 1
		git submodule update --init --recursive
		./build.sh
		./configure
		make -j "$(nproc)"
		make install
		mkdir /etc/nginx/modsec
		wget -P /etc/nginx/modsec/ https://raw.githubusercontent.com/SpiderLabs/ModSecurity/v3/master/modsecurity.conf-recommended
		mv /etc/nginx/modsec/modsecurity.conf-recommended /etc/nginx/modsec/modsecurity.conf

		# Enable ModSecurity in Nginx
		if [[ $MODSEC_ENABLE == 'y' ]]; then
			sed -i 's/SecRuleEngine DetectionOnly/SecRuleEngine On/' /etc/nginx/modsec/modsecurity.conf
		fi
	fi

	# Download ngx_http_redis
	if [[ $HTTPREDIS == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		wget -O "ngx_http_redis-${HTTPREDIS_VER}.tar.gz" "https://github.com/osokin/ngx_http_redis/archive/refs/tags/${HTTPREDIS_VER}.tar.gz" || exit 1
		tar xaf ngx_http_redis-${HTTPREDIS_VER}.tar.gz
	fi

	# Download ngx_devel_kit if LUA = no
	if [[ $SETMISC == 'y' && $LUA == 'n' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/simplresty/ngx_devel_kit/archive/v${NGINX_DEV_KIT}.tar.gz
		tar xaf v${NGINX_DEV_KIT}.tar.gz
	fi

	# Download echo-nginx-module
	if [[ $NGXECHO == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/openresty/echo-nginx-module/archive/refs/tags/v${NGXECHO_VER}.tar.gz
		tar xaf v${NGXECHO_VER}.tar.gz
	fi

####### My addition

        # Download auth-pam-module
        if [[ $AUTHPAM == 'y' ]]; then
                cd /usr/local/src/nginx/modules || exit 1
                wget https://github.com/sto/ngx_http_auth_pam_module/archive/refs/tags/v${AUTHPAM_VER}.tar.gz
                tar xaf v${AUTHPAM_VER}.tar.gz
        fi

        # Download upstream-fair-module
        if [[ $USFAIR == 'y' ]]; then
                cd /usr/local/src/nginx/modules || exit 1

                # Fixes applied, recommended per https://share.google/aimode/JFL7z51xLcSQasnuc
                wget https://codeload.github.com/itoffshore/nginx-upstream-fair/zip/refs/heads/master -O upstream_fair_module.zip
                unzip -o upstream_fair_module.zip || exit 1
                
                # These were the old configs, kept for posterity's sake -- can be removed
                ##wget https://codeload.github.com/gnosek/nginx-upstream-fair/zip/refs/heads/master -O upstream_fair_module.zip
                #wget https://codeload.github.com/sysulq/nginx-upstream-fair/zip/refs/heads/master -O upstream_fair_module.zip
                #unzip upstream_fair_module.zip

                ## fixes required -- see another fork's diff here: https://github.com/gnosek/nginx-upstream-fair/commit/ff979a48a0ccb9217437021b5eb9378448c2bd9e

                #sed 's/&& us->default_port == 0//g' /usr/local/src/nginx/modules/nginx-upstream-fair-master/ngx_http_upstream_fair_module.c > /usr/local/src/nginx/modules/nginx-upstream-fair-master/fixed.txt
                #sed 's/u.port = (in_port_t) (us->port ? us->port : us->default_port)/u.port = us->port/g' /usr/local/src/nginx/modules/nginx-upstream-fair-master/fixed.txt > /usr/local/src/nginx/modules/nginx-upstream-fair-master/ngx_http_upstream_fair_module.c
                #rm /usr/local/src/nginx/modules/nginx-upstream-fair-master/fixed.txt
        fi

####### END My additions

	# Download zlib-ng
	if [[ $ZLIBNG == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/zlib-ng/zlib-ng/archive/refs/tags/${ZLIBNG_VER}.tar.gz
		tar xaf ${ZLIBNG_VER}.tar.gz
		cd zlib-ng-${ZLIBNG_VER} || exit 1
		./configure
		make -j "$(nproc)"
		make test
	fi

	# Download pcre2
	if [[ $PCRE2 == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		wget https://github.com/PCRE2Project/pcre2/releases/download/pcre2-${PCRE2_VER}/pcre2-${PCRE2_VER}.tar.gz
		tar xaf pcre2-${PCRE2_VER}.tar.gz
	fi

	# Download ngx_waf
	if [[ $NGXWAF == 'y' ]]; then
		cd /usr/local/src/nginx/modules || exit 1
		git clone --depth 1 -b master --single-branch https://github.com/ADD-SP/ngx_waf.git
		cd ngx_waf || exit 1
		make -j "$(nproc)"
		cd /usr/local/src/nginx/modules || exit 1
		git clone --depth 1 https://github.com/libinjection/libinjection.git
		cd libinjection || exit 1
		./autogen.sh
		./configure --prefix=/usr/local/libinjection
		make -j "$(nproc)"
		make install
		export LIB_INJECTION=/usr/local/libinjection
		cd /usr/local/src/nginx/modules || exit 1
		git clone --depth 1 --branch stable https://github.com/jedisct1/libsodium.git
		cd libsodium || exit 1
		./configure --prefix=/usr/local/libsodium --with-pic
		make -j"$(nproc)"
		make check -j "$(nproc)"
		make install
		export LIB_SODIUM=/usr/local/libsodium
		cd /usr/local/src/nginx/modules || exit 1
		git clone --depth 1 https://github.com/troydhanson/uthash.git
		export LIB_UTHASH=/usr/local/src/nginx/modules/uthash
	fi

	# Download and extract of Nginx source code
	cd /usr/local/src/nginx/ || exit 1
	wget -qO- http://nginx.org/download/nginx-${NGINX_VER}.tar.gz | tar zxf -
	cd nginx-${NGINX_VER} || exit 1

	# As the default nginx.conf does not work, we download a clean and working conf from my GitHub.
	# We do it only if it does not already exist, so that it is not overriten if Nginx is being updated
	if [[ ! -e /etc/nginx/nginx.conf ]]; then
		mkdir -p /etc/nginx
		cd /etc/nginx || exit 1
		wget https://raw.githubusercontent.com/pksml85/nginx-autoinstall/master/conf/nginx.conf
	fi
	cd /usr/local/src/nginx/nginx-${NGINX_VER} || exit 1

	# Optional options
	if [[ $LUA == 'y' ]]; then
		NGINX_OPTIONS=$(
			echo " $NGINX_OPTIONS"
			echo --with-ld-opt="-Wl,-rpath,/usr/local/lib/"
		)
	fi

	# Optional modules
	if [[ $LIBRESSL == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --with-openssl=/usr/local/src/nginx/modules/libressl-${LIBRESSL_VER}
		)
	fi

	if [[ $PAGESPEED == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--add-module=/usr/local/src/nginx/modules/incubator-pagespeed-ngx-${NPS_VER}-stable"
		)
	fi

	if [[ $BROTLI == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--add-module=/usr/local/src/nginx/modules/ngx_brotli"
		)
	fi

	if [[ $HEADERMOD == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--add-module=/usr/local/src/nginx/modules/headers-more-nginx-module"
		)
	fi

	if [[ $GEOIP == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--add-module=/usr/local/src/nginx/modules/ngx_http_geoip2_module-${GEOIP2_VER}"
		)
	fi

	if [[ $OPENSSL == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--with-openssl=/usr/local/src/nginx/modules/openssl-${OPENSSL_VER}"
		)
	fi

	if [[ $CACHEPURGE == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--add-module=/usr/local/src/nginx/modules/ngx_cache_purge"
		)
	fi

	if [[ $SUBFILTER == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--add-module=/usr/local/src/nginx/modules/ngx_http_substitutions_filter_module"
		)
	fi

	# Lua
	if [[ $LUA == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--add-module=/usr/local/src/nginx/modules/ngx_devel_kit-${NGINX_DEV_KIT}"
		)
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo "--add-module=/usr/local/src/nginx/modules/lua-nginx-module-${LUA_NGINX_VER}"
		)
	fi

	if [[ $FANCYINDEX == 'y' ]]; then
		git clone --depth 1 --quiet https://github.com/aperezdc/ngx-fancyindex.git /usr/local/src/nginx/modules/fancyindex
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/fancyindex
		)
	fi

	if [[ $WEBDAV == 'y' ]]; then
		git clone --depth 1 --quiet https://github.com/arut/nginx-dav-ext-module.git /usr/local/src/nginx/modules/nginx-dav-ext-module
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --with-http_dav_module --add-module=/usr/local/src/nginx/modules/nginx-dav-ext-module
		)
	fi

	if [[ $VTS == 'y' ]]; then
		git clone --depth 1 --quiet https://github.com/vozlt/nginx-module-vts.git /usr/local/src/nginx/modules/nginx-module-vts
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/nginx-module-vts
		)
	fi

	if [[ $RTMP == 'y' ]]; then

####### My addition
	# https://claude.ai/chat/8f483a34-2a5e-499a-bd66-1e5bd109d678
	# Fork of arut's module, maintained by FreeBSD's nginx packager
	git clone --quiet --depth 1 --branch v1.3.1 \
		https://github.com/sysadmin-labs/nginx-rtmp-module.git \
		/usr/local/src/nginx/modules/nginx-rtmp-module   # pinned release
####### END My additions

#		git clone --quiet https://github.com/arut/nginx-rtmp-module.git /usr/local/src/nginx/modules/nginx-rtmp-module
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/nginx-rtmp-module
		)
	fi

	if [[ $TESTCOOKIE == 'y' ]]; then
		git clone --depth 1 --quiet https://github.com/kyprizel/testcookie-nginx-module.git /usr/local/src/nginx/modules/testcookie-nginx-module
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/testcookie-nginx-module
		)
	fi

	if [[ $MODSEC == 'y' ]]; then
		git clone --depth 1 --quiet https://github.com/SpiderLabs/ModSecurity-nginx.git /usr/local/src/nginx/modules/ModSecurity-nginx
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/ModSecurity-nginx
		)
	fi

	if [[ $REDIS2 == 'y' ]]; then
		git clone --depth 1 --quiet https://github.com/openresty/redis2-nginx-module.git /usr/local/src/nginx/modules/redis2-nginx-module
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/redis2-nginx-module
		)
	fi

	if [[ $HTTPREDIS == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/ngx_http_redis-${HTTPREDIS_VER}
		)
	fi

	if [[ $SRCACHE == 'y' ]]; then
		git clone --depth 1 --quiet https://github.com/openresty/srcache-nginx-module.git /usr/local/src/nginx/modules/srcache-nginx-module
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/srcache-nginx-module
		)
	fi

	if [[ $SETMISC == 'y' ]]; then
		git clone --depth 1 --quiet https://github.com/openresty/set-misc-nginx-module.git /usr/local/src/nginx/modules/set-misc-nginx-module
	if [[ $LUA == 'n' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
				echo --add-module=/usr/local/src/nginx/modules/ngx_devel_kit-${NGINX_DEV_KIT}
		)
	fi
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/set-misc-nginx-module
		)
	fi

	if [[ $NGXECHO == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/echo-nginx-module-${NGXECHO_VER}
		)
	fi

####### My addition

        if [[ $AUTHPAM == 'y' ]]; then
                NGINX_MODULES=$(
                        echo "$NGINX_MODULES"
                        echo --add-module=/usr/local/src/nginx/modules/ngx_http_auth_pam_module-${AUTHPAM_VER}
                )
        fi

        if [[ $USFAIR == 'y' ]]; then
                NGINX_MODULES=$(
                        echo "$NGINX_MODULES"
                        echo --add-module=/usr/local/src/nginx/modules/nginx-upstream-fair-master
                )
        fi

####### END My addition

	if [[ $ZLIBNG == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --with-zlib=/usr/local/src/nginx/modules/zlib-ng-${ZLIBNG_VER}
		)
	fi

	if [[ $PCRE2 == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --with-pcre=/usr/local/src/nginx/modules/pcre2-${PCRE2_VER}
		)
	fi

	if [[ $NGXWAF == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --add-module=/usr/local/src/nginx/modules/ngx_waf
		)
	fi

	# Cloudflare's TLS Dynamic Record Resizing patch
	if [[ $TLSDYN == 'y' ]]; then
		wget https://raw.githubusercontent.com/nginx-modules/ngx_http_tls_dyn_size/refs/heads/master/nginx__dynamic_tls_records_1.27.5%2B.patch -O tcp-tls.patch
		# Only apply if the patch is compatible with this nginx version
		# A partial application would leave the source tree in a broken state
		if patch -p1 --dry-run --batch <tcp-tls.patch >/dev/null 2>&1; then
			patch -p1 <tcp-tls.patch
		else
			echo "Warning: TLS Dynamic Records patch is not compatible with nginx $NGINX_VER... Skipping"
		fi
	fi

	# Use the OpenSSL library instead of the Nginx original function.
	if [[ $OPENSSL == 'y' ]]; then
		wget https://raw.githubusercontent.com/kn007/patch/refs/heads/master/use_openssl_md5_sha1.patch -O use_openssl_md5_sha1.patch
		if patch -p1 --dry-run --batch <use_openssl_md5_sha1.patch >/dev/null 2>&1; then
			patch -p1 <use_openssl_md5_sha1.patch
		else
			echo "Warning: OpenSSL md5/sha1 patch is not compatible with nginx $NGINX_VER... Skipping"
		fi
	fi

	# use zlib-ng instead of zlib
	if [[ $ZLIBNG == 'y' ]]; then
		wget https://raw.githubusercontent.com/pksml85/nginx-autoinstall/refs/heads/master/patches/nginx_zlib-ng.patch -O nginx_zlib-ng.patch
		patch -p1 <nginx_zlib-ng.patch
	fi

####### My addition

	# https://claude.ai/chat/2e842d2f-6727-49dc-b9f1-dea78f4898e5

	# OpenResty socket_cloexec patch - required for ngx.pipe (lua-nginx-module checks for it at configure time)
	if [[ $LUA == 'y' ]]; then
		cd /usr/local/src/nginx/nginx-${NGINX_VER} || { echo "ERROR: nginx source not found"; exit 1; }
		SOCKET_CLOEXEC_URL=${SOCKET_CLOEXEC_URL:-"https://raw.githubusercontent.com/openresty/openresty/master/patches/nginx/${NGINX_VER}/nginx-${NGINX_VER}-socket_cloexec.patch"}
		wget "$SOCKET_CLOEXEC_URL" -O socket_cloexec.patch || { echo "ERROR: could not download socket_cloexec patch for nginx $NGINX_VER - existing nginx left untouched"; exit 1; }
		if patch -p1 --dry-run --batch <socket_cloexec.patch >/dev/null 2>&1; then
			patch -p1 <socket_cloexec.patch
		else
			echo "ERROR: socket_cloexec patch does not apply to nginx $NGINX_VER - existing nginx left untouched"
			exit 1
		fi
	fi

####### END My additions

####### My addition: switch to nginx's native HTTP3 module. Cloudflare's is outdated.

	# HTTP3 - native nginx module (nginx >= 1.25). Cloudflare's quiche patch no longer exists.
	# With OpenSSL < 3.5 nginx uses its QUIC compatibility layer (no 0-RTT/early data).
	if [[ $HTTP3 == 'y' ]]; then
		NGINX_MODULES=$(
			echo "$NGINX_MODULES"
			echo --with-http_v3_module
		)
	fi

####### END My addition

	# Cloudflare's Cloudflare's full HPACK encoding patch
	if [[ $HPACK == 'y' ]]; then
		if [[ $HTTP3 == 'n' ]]; then
			# Working Patch from https://github.com/hakasenyang/openssl-patch/issues/2#issuecomment-413449809
			wget https://raw.githubusercontent.com/hakasenyang/openssl-patch/master/nginx_hpack_push_1.15.3.patch -O nginx_http2_hpack.patch

		else
			# Same patch as above but fixed conflicts with the HTTP/3 patch
			wget https://raw.githubusercontent.com/pksml85/nginx-autoinstall/master/patches/nginx_hpack_push_with_http3.patch -O nginx_http2_hpack.patch
		fi
		patch -p1 <nginx_http2_hpack.patch

		NGINX_OPTIONS=$(
			echo "$NGINX_OPTIONS"
			echo --with-http_v2_hpack_enc
		)
	fi

	if [[ $LUA == 'y' ]]; then
		export LUAJIT_LIB=/usr/local/lib/
		export LUAJIT_INC=/usr/local/include/luajit-2.1/
	fi

	./configure $NGINX_OPTIONS $NGINX_MODULES || { echo "ERROR: configure failed - existing nginx left untouched"; exit 1; }

	if [[ $NGXWAF == 'y' ]]; then
		sed -i 's/^\(CFLAGS.*\)/\1 -fstack-protector-strong -Wno-sign-compare -Wno-unused-function/' objs/Makefile
	fi

####### My addition
        echo ./configure $NGINX_OPTIONS $NGINX_MODULES >> config_command.txt
####### END My addition

####### My addition: backup old nginx binary with version and timestamp in filename, backup lua also

	make -j "$(nproc)" || { echo "ERROR: make failed - existing nginx left untouched"; exit 1; }
	# Keep a versioned copy of the current binary before make install replaces it
	# (make install itself only keeps one previous copy, as /usr/sbin/nginx.old)
	if [[ -x /usr/sbin/nginx ]]; then
		OLD_NGINX_VER=$(/usr/sbin/nginx -v 2>&1 | cut -d/ -f2)
		NGINX_BACKUP="/usr/sbin/nginx-${OLD_NGINX_VER}"
		# Don't overwrite an existing backup (e.g. when rebuilding the same version)
		if [[ -e $NGINX_BACKUP ]]; then
			NGINX_BACKUP="${NGINX_BACKUP}-$(date +%Y%m%d-%H%M%S)"
		fi
		cp -p /usr/sbin/nginx "$NGINX_BACKUP" && echo "Backed up current nginx binary to $NGINX_BACKUP"
		# Also snapshot the Lua libraries that match this binary (lua-resty-core must
		# match lua-nginx-module exactly), so a rollback can restore both together
		if [[ -d /etc/nginx/lib/lua ]]; then
			LUA_BACKUP="/etc/nginx/lib/lua-backup-${NGINX_BACKUP#/usr/sbin/nginx-}.tar.gz"
			tar -czf "$LUA_BACKUP" -C /etc/nginx/lib lua && echo "Backed up Lua libraries to $LUA_BACKUP"
		fi
	fi

	make install || { echo "ERROR: make install failed"; exit 1; }

	# Install the Lua libraries only now that the matching lua-nginx-module is installed
	if [[ $LUA == 'y' ]]; then
		(cd /usr/local/src/nginx/modules/lua-resty-core-${LUA_RESTYCORE_VER} && make install PREFIX=/etc/nginx) || exit 1
		(cd /usr/local/src/nginx/modules/lua-resty-lrucache-${LUA_RESTYLRUCACHE_VER} && make install PREFIX=/etc/nginx) || exit 1
	fi

####### END My addition

####### My addition: commenting out the following lines
#       # remove debugging symbols
#       strip -s /usr/sbin/nginx
####### END My addition

	# Nginx installation from source does not add an init script for systemd and logrotate
	# Using the official systemd script and logrotate conf from nginx.org
	if [[ ! -e /lib/systemd/system/nginx.service ]]; then
		cd /lib/systemd/system/ || exit 1
		wget https://raw.githubusercontent.com/pksml85/nginx-autoinstall/master/conf/nginx.service
		# Enable nginx start at boot
		systemctl enable nginx
	fi

	if [[ ! -e /etc/logrotate.d/nginx ]]; then
		cd /etc/logrotate.d/ || exit 1
		wget https://raw.githubusercontent.com/pksml85/nginx-autoinstall/master/conf/nginx-logrotate -O nginx
	fi

	# Nginx's cache directory is not created by default
	if [[ ! -d /var/cache/nginx ]]; then
		mkdir -p /var/cache/nginx
	fi

	# We add the sites-* folders as some use them.
	if [[ ! -d /etc/nginx/sites-available ]]; then
		mkdir -p /etc/nginx/sites-available
	fi
	if [[ ! -d /etc/nginx/sites-enabled ]]; then
		mkdir -p /etc/nginx/sites-enabled
	fi
	if [[ ! -d /etc/nginx/conf.d ]]; then
		mkdir -p /etc/nginx/conf.d
	fi
	if [[ -d /etc/nginx/conf.d && $LUA == 'y' ]]; then
		# add necessary `lua_package_path` directive to `nginx.conf`, in the http context
		echo -e 'lua_package_path "/etc/nginx/lib/lua/?.lua;;";' >/etc/nginx/conf.d/lua_package_path.conf
	fi

####### My addition: restart nginx binary option (asked after module selection)

	# Restart Nginx (optional) - test the config first so a bad config doesn't take the site down
	if [[ $HEADLESS != "y" ]]; then
		echo ""
		while [[ $RESTART_NGINX != "y" && $RESTART_NGINX != "n" ]]; do
			read -rp "Restart the nginx service now? [y/n]: " -e -i y RESTART_NGINX
		done
	fi
	if [[ $RESTART_NGINX == 'y' ]]; then
		if /usr/sbin/nginx -t; then
			systemctl restart nginx
			systemctl --no-pager status nginx
		else
			echo "ERROR: nginx -t failed - nginx was NOT restarted (the old process is still running)"
		fi
	else
		echo "Skipping restart. The new binary is installed at /usr/sbin/nginx, but the running"
		echo "process is still the old version until you run: nginx -t && systemctl restart nginx"
	fi

####### END My addition

	# Block Nginx from being installed via APT
	if [[ $(lsb_release -si) == "Debian" ]] || [[ $(lsb_release -si) == "Ubuntu" ]]; then
		cd /etc/apt/preferences.d/ || exit 1
		echo -e 'Package: nginx*\nPin: release *\nPin-Priority: -1' >nginx-block
	fi

####### My addition: commented out the rm line
        # Removing temporary Nginx and modules files
        ####### rm -r /usr/local/src/nginx
####### END My addition

	# We're done !
	echo "Installation done."
	exit
	;;
2) # Uninstall Nginx
	if [[ $HEADLESS != "y" ]]; then
		while [[ $RM_CONF != "y" && $RM_CONF != "n" ]]; do
			read -rp "       Remove configuration files ? [y/n]: " -e -i n RM_CONF
		done
		while [[ $RM_LOGS != "y" && $RM_LOGS != "n" ]]; do
			read -rp "       Remove logs files ? [y/n]: " -e -i n RM_LOGS
		done
	fi
	# Stop Nginx
	systemctl stop nginx

	# Removing Nginx files and modules files
	rm -r /usr/local/src/nginx \
		/usr/sbin/nginx* \
		/usr/local/bin/luajit* \
		/usr/local/include/luajit* \
		/etc/logrotate.d/nginx \
		/var/cache/nginx \
		/lib/systemd/system/nginx.service \
		/etc/systemd/system/multi-user.target.wants/nginx.service

	# Reload systemctl
	systemctl daemon-reload

	# Remove conf files
	if [[ $RM_CONF == 'y' ]]; then
		rm -r /etc/nginx/
	fi

	# Remove logs
	if [[ $RM_LOGS == 'y' ]]; then
		rm -r /var/log/nginx
	fi

	# Remove Nginx APT block
	if [[ $(lsb_release -si) == "Debian" ]] || [[ $(lsb_release -si) == "Ubuntu" ]]; then
		rm /etc/apt/preferences.d/nginx-block
	fi

	# We're done !
	echo "Uninstallation done."

	exit
	;;
3) # Update the script
	wget https://raw.githubusercontent.com/pksml85/nginx-autoinstall/master/nginx-autoinstall.sh -O nginx-autoinstall.sh
	chmod +x nginx-autoinstall.sh
	echo ""
	echo "Update done."
	sleep 2
	./nginx-autoinstall.sh
	exit
	;;
4) # Install Bad Bot Blocker
	echo ""
	echo "This will install Nginx Bad Bot and User-Agent Blocker."
	echo ""
	echo "First step is to download the install script."
	echo ""
	read -n1 -r -p " press any key to continue..."
	echo ""

	wget https://raw.githubusercontent.com/mitchellkrogza/nginx-ultimate-bad-bot-blocker/master/install-ngxblocker -O /usr/local/sbin/install-ngxblocker
	chmod +x /usr/local/sbin/install-ngxblocker

	echo ""
	echo "Install script has been downloaded."
	echo ""
	echo "Second step is to run the install-ngxblocker script in DRY-MODE,"
	echo "which will show you what changes it will make and what files it will download for you.."
	echo "This is only a DRY-RUN so no changes are being made yet."
	echo ""
	read -n1 -r -p " press any key to continue..."
	echo ""

	cd /usr/local/sbin || exit 1
	./install-ngxblocker

	echo ""
	echo "Third step is to run the install script with the -x parameter,"
	echo "to download all the necessary files from the repository.."
	echo ""
	read -n1 -r -p " press any key to continue..."
	echo ""

	cd /usr/local/sbin/ || exit 1
	./install-ngxblocker -x
	chmod +x /usr/local/sbin/setup-ngxblocker
	chmod +x /usr/local/sbin/update-ngxblocker

	echo ""
	echo "All the required files have now been downloaded to the correct folders,"
	echo " on Nginx for you directly from the repository."
	echo ""
	echo "Fourth step is to run the setup-ngxblocker script in DRY-MODE,"
	echo "which will show you what changes it will make and what files it will download for you."
	echo "This is only a DRY-RUN so no changes are being made yet."
	echo ""
	read -n1 -r -p " press any key to continue..."
	echo ""

	cd /usr/local/sbin/ || exit 1
	./setup-ngxblocker -e conf

	echo ""
	echo "Fifth step is to run the setup script with the -x parameter,"
	echo "to make all the necessary changes to your nginx.conf (if required),"
	echo "and also to add the required includes into all your vhost files."
	echo ""
	read -n1 -r -p " press any key to continue..."
	echo ""

	cd /usr/local/sbin/ || exit 1
	./setup-ngxblocker -x -e conf

	echo ""
	echo "Sixth step is to test your nginx configuration"
	echo ""
	read -n1 -r -p " press any key to continue..."
	echo ""

	/usr/sbin/nginx -t

	echo ""
	echo "Seventh step is to restart Nginx,"
	echo "and the Bot Blocker will immediately be active and protecting all your web sites."
	echo ""
	read -n1 -r -p " press any key to continue..."
	echo ""

	/usr/sbin/nginx -t && systemctl restart nginx

	echo "That's it, the blocker is now active and protecting your sites from thousands of malicious bots and domains."
	echo ""
	echo "For more info, visit: https://github.com/mitchellkrogza/nginx-ultimate-bad-bot-blocker"
	echo ""
	sleep 2
	exit
	;;
*) # Exit
	exit
	;;

esac
