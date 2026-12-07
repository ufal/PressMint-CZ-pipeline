.DEFAULT_GOAL := help
MAKEFLAGS += --no-print-directory

VENV_DIR=.venv
export PATH := $(abspath $(VENV_DIR)/bin):$(PATH)

-include .env
export

DEVICE = cpu

FLEXIPIPE = ../flexipipe/.venv/bin/python -m flexipipe

PERO_OCR_COMMIT := b5ced044e7f6e44f34b257ed75a527f01f91b482
PERO_OCR_STAMP = $(VENV_DIR)/.pero-ocr-$(PERO_OCR_COMMIT)

PERO_OCR_DEVICE := $(DEVICE)
PERO_OCR_MODEL_URL := https://nextcloud.fit.vutbr.cz/public.php/dav/files/NtAbHTNkZFpapdJ
PERO_OCR_MODEL_NAME := pero_eu_cz_print_newspapers_2022-09-26
PERO_OCR_MODEL_ARCHEXT := zip
PERO_OCR_MODEL_CONFIG := Models/$(PERO_OCR_MODEL_NAME)/config_cpu.ini


# https://nextcloud.fit.vutbr.cz/s/6jNgze6fLYXQBgq?dir=/textbite/models
YOLO_MODEL_URL := https://nextcloud.fit.vutbr.cz/public.php/dav/files/6jNgze6fLYXQBgq/textbite/models/yolo-m-1200.pt
YOLO_MODEL := Models/textbite/yolo-m-1200.pt


PERLBREW_ROOT=~/perl5/perlbrew
PERL := $(shell test -n "$(USE_PERL)" && echo -n "$(PERLBREW_ROOT)/perls/$(USE_PERL)/bin/perl" || echo -n "perl")

##$SAMPLE## Set to 1 to use sample data instead of full data
SAMPLE ?= 0

PATCHDIR := $(shell pwd)/NOTEXISTINGDIR

##$DATA## Base directory for data processing (default: ./Data, when SAMPLE=1 then ./Sample)
DATA ?= $(shell pwd)/Data/
SAMPLE_SOURCE_SOURCE = $(shell pwd)/Data/source
SAMPLE_DIRNAME = Sample
##$SAMPLE_UUIDs_FILE## File containing UUIDs of samples to process
SAMPLE_UUIDs_FILE = $(shell pwd)/DataManual/sample-issues.paths.uuid
ifeq ($(SAMPLE),1)
DATA := $(shell pwd)/$(SAMPLE_DIRNAME)/
endif

CONFIG := $(shell pwd)/DataManual/config_PressMint-CZ.xml

IN := ${DATA}source
WORK := ${DATA}work
VIZ := ${DATA}viz
DIST := ${DATA}dist
TASKS := ${DATA}/tasks

INjson := ${IN}/json
INjsonPeriodicals := ${IN}/json-periodicals
INuuid := ${IN}/work-uuid
INtxt := ${IN}/txt
INimg := ${IN}/img
INmods := ${IN}/mods

TASKS_PERIODICALS := ${TASKS}/periodicals.tasks
TASKS_VOLUMES := ${TASKS}/volumes.tasks
TASKS_ISSUES := ${TASKS}/issues.tasks
TASKS_TEI_COMPONENTS := ${TASKS}/tei-components.tasks

JSONissues := ${WORK}/json-issues
idMapping := ${WORK}/idMapping
TEIheader := ${WORK}/tei-header
xmlOCR := ${WORK}/ocrXML
altoOCR := ${WORK}/ocrALTO
vizOCR := ${VIZ}/ocr
vizOCRxml := $(vizOCR)-xml
vizLAYOUT := ${VIZ}/layout
vizLAYOUTxml := $(vizLAYOUT)-xml
vizLAYOUTalto := $(vizLAYOUT)-alto
vizLAYOUTregions := $(vizLAYOUT)-regions
vizLAYOUTmerge := $(vizLAYOUT)-all
vizTEI := ${VIZ}/tei
vizLAYOUTanalysis := $(vizLAYOUT)-analysis
vizTEIlayout := ${VIZ}/tei-layout

CACHE := ${WORK}/cache

imageRegions := ${WORK}/imageRegions
separators := ${WORK}/separators
layoutAnalysis := ${WORK}/layoutAnalysis
LAYOUT_ANALYSIS_SCRIPTS := Scripts/layoutAnalysis
TEItext := ${WORK}/tei-text
TEIfacs := ${WORK}/tei-facs
TEItextTT := ${WORK}/tei-text.TT
TEItextANA := ${WORK}/tei-text.ana
TEI := ${DIST}/tei
TEIANA := ${DIST}/tei-ana
UDPIPE := ${WORK}/udpipe
NAMETAG := ${WORK}/nametag
CORPUS_TEMPLATE := $(WORK)/PressMint-CZ.xml

LOGDIR := $(shell pwd)/Logs/
TAXONOMIES :=$(shell pwd)/DataManual/Taxonomies/

JAVA-MEMORY =
JM := $(shell test -n "$(JAVA-MEMORY)" && echo -n "-Xmx$(JAVA-MEMORY)g")
JAVA-MEMORY-GB = $(shell java $(JM) -XX:+PrintFlagsFinal -version 2>&1| grep " MaxHeapSize"|sed "s/^.*= *//;s/ .*$$//"|awk '{print "\t" $$1/1024/1024/1024}')
SAXON := java $(JM) -jar Scripts/bin/saxon.jar

SLURM_MAX_CONCURRENT ?= 30
##$SLURM_ARRAY_SIZE## max number of tasks in one slurm array submission (capped by the cluster's MaxArraySize-1)
SLURM_ARRAY_SIZE ?= 10000
##$SLURM_ARRAY_START## first line of the task list to process (next submission: START + number of submitted tasks)
SLURM_ARRAY_START ?= 1
# array indices must be < MaxArraySize; computed in the recipe shell, NOT with $(shell) in a
# variable: all variables are exported (line 8) and make >= 4.4 expands exported variables for
# every $(shell) call, so a recursive variable using $(shell) expands to empty there
SLURM_ARRAY_N_SH = MAXIDX=$$(scontrol show config 2>/dev/null | awk '$$1=="MaxArraySize"{print $$3-1}'); \
	MAXIDX=$${MAXIDX:-9999}; N=$$(( $(SLURM_ARRAY_SIZE) < MAXIDX ? $(SLURM_ARRAY_SIZE) : MAXIDX ))
##$SLURM_EXCLUDE## cluster nodes that should not be used by slurm-* targets (space or comma separated, e.g. SLURM_EXCLUDE="node1 node2")
SLURM_EXCLUDE ?=
comma := ,
SBATCH_EXCLUDE = $(if $(strip $(SLURM_EXCLUDE)),--exclude=$(subst $(eval) ,$(comma),$(strip $(subst $(comma), ,$(SLURM_EXCLUDE)))))

ifdef COMPONENT_PATH
UUID_PATH := 	$(shell jq -r 'select(.uuid_path != null) | .uuid_path' $(idMapping)/$(COMPONENT_PATH).jsonl | head -n 1|cut -d '/' -f 1-3)
endif

ifdef UUID_PATH

periodical := $(shell echo "$(UUID_PATH)"| cut -d '/' -f 1)
periodicalvolume := $(shell echo "$(UUID_PATH)"| cut -d '/' -f 2)
periodicalitem := $(shell echo "$(UUID_PATH)"| cut -d '/' -f 3)
page := $(shell echo "$(UUID_PATH)"| cut -d '/' -f 4)

periodicals := $(periodical)
periodicalvolumes := $(periodicalvolume)
periodicalitems := $(periodicalitem)
pages := $(page)

UUID_PATH_LEVEL := $(shell echo "$(UUID_PATH)"|tr -cd '/' | wc -c)

else
collection_uuid := 
periodicals := $(shell test -f "$(collection_uuid)" && cat $(collection_uuid) | tr "\n" " ")
collection := $(basename $(notdir $(collection_uuid)))

periodical_uuid := 
periodicalvolumes := $(shell test -f "$(periodical_uuid)" && cat $(periodical_uuid) | tr "\n" " ")
periodical := $(basename $(notdir $(periodical_uuid)))

periodicalvolume_uuid := 
periodicalitems := $(shell test -f "$(periodicalvolume_uuid)" && cat $(periodicalvolume_uuid) | tr "\n" " ")
periodicalvolume := $(basename $(notdir $(periodicalvolume_uuid)))

periodicalitem_uuid := 
pages := $(shell test -f "$(periodicalitem_uuid)" && cat $(periodicalitem_uuid) | tr "\n" " ")
periodicalitem := $(basename $(notdir $(periodicalitem_uuid)))
endif


-include Makefile.dev
-include Makefile.deprecated
-include Makefile.PressMint
-include Makefile.patch

ifneq ($(SAMPLE),1)
$(IN)/PressMint-CZ-issues.json: $(IN)
	cat DataManual/issues.json |jq '.issues |= map(select(.include == true))' > $@

$(IN)/PressMint-CZ-issues.uuid: $(IN)/PressMint-CZ-issues.json
	jq -r '.issues[]|.uuid' $< > $@
filter-issues: $(IN)/PressMint-CZ-issues.uuid
endif

###### data downloading

# PressMint data gathering starting point
## get-PressMint-CZ-periodicals ## starting point for getting data 
#### when SAMPLE=1, it will get only sample data defined in $(SAMPLE_UUIDs_FILE) 
#### otherwise all data derived from DataManual/issues.json where include == true is used)
get-PressMint-CZ-periodicals: $(IN)/PressMint-CZ-issues.uuid
ifeq ($(SAMPLE),1)
	@echo "Skipping data downloading: SAMPLE mode active."
	make get-PressMint-CZ-sample-periodicals
	# make -k -j$(MODS_JOBS) get-mods ## nothing more useful
else	
	make get-periodicals collection_uuid=$<
	# make -k -j$(MODS_JOBS) get-mods ## nothing more useful
endif

get-PressMint-CZ-sample-periodicals:
ifeq ($(SAMPLE),1)
	for p in `cat $(SAMPLE_UUIDs_FILE)`; \
	do \
	  mkdir -p $(INjson)/$$p; \
	  mkdir -p $(INuuid)/$$p; \
	  mkdir -p $(INtxt)/$$p; \
	  test -d $(SAMPLE_SOURCE_SOURCE)/json/$$p && cp -r $(SAMPLE_SOURCE_SOURCE)/json/$$p $(INjson)/$$p; \
	  test -d $(SAMPLE_SOURCE_SOURCE)/work-uuid/$$p && cp -r $(SAMPLE_SOURCE_SOURCE)/work-uuid/$$p $(INuuid)/$$p; \
	  test -d $(SAMPLE_SOURCE_SOURCE)/txt/$$p && cp -r $(SAMPLE_SOURCE_SOURCE)/txt/$$p/* $(INtxt)/$$p; \
		path=""; \
		for uuid in `echo "$$p" | tr '/' ' '` ; \
		do \
		  path="$${path:+$$path/}$$uuid"; \
		  jq . $(SAMPLE_SOURCE_SOURCE)/json/$$path.json > $(INjson)/$$path.json ; \
		done; \
		find $(INtxt)/$$p -type f -name "*.txt" \
		  | sed 's@^.*txt/\(.*\).txt$$@make SAMPLE=1 get-page-image UUID_PATH=\1@'| sh ; \
	done
	find $(IN) -type d -empty -delete
else	
	@echo "Available only in SAMPLE mode."
endif


##get-periodicals## loop periodical(issues) to get volumes
get-periodicals-UUID = $(addprefix get-periodicals-, $(periodicals))
get-periodicals: $(get-periodicals-UUID)
$(get-periodicals-UUID): get-periodicals-%:
ifeq ($(SAMPLE),1)
	@echo "Skipping data downloading: SAMPLE mode active."
else	
	mkdir -p $(INjson)	$(INuuid)
	test -f $(INjson)/$*.json \
	|| curl 'https://api.kramerius.mzk.cz/search/api/client/v7.0/search?q=(model:periodicalvolume)%20AND%20(own_parent.pid:uuid%5C:$*)%20AND%20(licenses:public)&fl=*&sort=date.min%20asc&rows=999&start=0' -H 'accept: application/json, text/plain, */*' \
	> $(INjson)/$*.json \
	&& cat $(INjson)/$*.json|jq -r '.response.docs[]|.pid| sub("^uuid:"; "")' \
	> $(INuuid)/$*.uuid \
	&& make get-periodicalvolumes periodical_uuid=$(INuuid)/$*.uuid
	make $(INjsonPeriodicals)/$*.json
endif



$(INjson)/$(periodical) $(INuuid)/$(periodical):
	mkdir -p $@
##get-periodicalvolumes## loop volumes to get items(copies)
get-periodicalvolumes-UUID = $(addprefix get-periodicalvolumes-, $(periodicalvolumes))
get-periodicalvolumes: $(get-periodicalvolumes-UUID)
$(get-periodicalvolumes-UUID): get-periodicalvolumes-%: $(INjson)/$(periodical) $(INuuid)/$(periodical)
	test -f $(INjson)/$(periodical)/$*.json \
	|| curl 'https://api.kramerius.mzk.cz/search/api/client/v7.0/search?q=(model:periodicalitem)%20AND%20(own_parent.pid:uuid%5C:$*)%20AND%20(licenses.facet:public%20OR%20licenses:public%20OR%20licenses_of_ancestors:public)&fl=*&sort=date.min%20asc&rows=999&start=0' -H 'accept: application/json, text/plain, */*'  \
	> $(INjson)/$(periodical)/$*.json
	cat $(INjson)/$(periodical)/$*.json|jq -r '.response.docs[]|.pid| sub("^uuid:"; "")' \
	> $(INuuid)/$(periodical)/$*.uuid
	make get-periodicalitems periodical=$(periodical) periodicalvolume_uuid=$(INuuid)/$(periodical)/$*.uuid




$(INjson)/$(periodical)/$(periodicalvolume) $(INuuid)/$(periodical)/$(periodicalvolume):
	mkdir -p $@
##get-periodicalitems## loop items(copies) to get pages
get-periodicalitems-UUID = $(addprefix get-periodicalitems-, $(periodicalitems))
get-periodicalitems: $(get-periodicalitems-UUID)
$(get-periodicalitems-UUID): get-periodicalitems-%: $(INjson)/$(periodical)/$(periodicalvolume) $(INuuid)/$(periodical)/$(periodicalvolume)
	test -f $(INjson)/$(periodical)/$(periodicalvolume)/$*.json \
	|| curl 'https://api.kramerius.mzk.cz/search/api/client/v7.0/search?q=(own_parent.pid:uuid%5C:$*)&fl=*&sort=rels_ext_index.sort%20asc&rows=999&start=0' -H 'accept: application/json, text/plain, */*'  \
	> $(INjson)/$(periodical)/$(periodicalvolume)/$*.json
	cat $(INjson)/$(periodical)/$(periodicalvolume)/$*.json|jq -r '.response.docs[]|.pid| sub("^uuid:"; "")' \
	> $(INuuid)/$(periodical)/$(periodicalvolume)/$*.uuid
	make get-page-ocr-texts periodical=$(periodical) periodicalvolume=$(periodicalvolume) periodicalitem_uuid=$(INuuid)/$(periodical)/$(periodicalvolume)/$*.uuid


##get-page-ocr-texts## loop pages to get ocr text [note: this is not used in result, because we are running custom ocrn original images]
$(INtxt)/$(periodical)/$(periodicalvolume)/$(periodicalitem):
	mkdir -p $@
get-page-ocr-texts-UUID = $(addprefix get-page-ocr-texts-, $(pages))
get-page-ocr-texts: $(get-page-ocr-texts-UUID)
$(get-page-ocr-texts-UUID): get-page-ocr-texts-%: $(INtxt)/$(periodical)/$(periodicalvolume)/$(periodicalitem)
	test -f $(INtxt)/$(periodical)/$(periodicalvolume)/$(periodicalitem)/$*.txt \
	|| curl 'https://api.kramerius.mzk.cz/search/api/client/v7.0/items/uuid:$*/ocr/text' -H 'accept: application/json, text/plain, */*' \
	> $(INtxt)/$(periodical)/$(periodicalvolume)/$(periodicalitem)/$*.txt


# loop pages to get metadata
# loop pages to get fascimiles

##get-page-image## loop pages to get image files
$(INimg)/$(periodical)/$(periodicalvolume)/$(periodicalitem):
	mkdir -p $@
get-page-image-UUID = $(addprefix get-page-image-, $(pages))
get-page-image: $(get-page-image-UUID)
	echo "INFO: downloading page images for $(UUID_PATH)"
	echo "INFO: $(get-page-image-UUID)"
$(get-page-image-UUID): get-page-image-%: $(INimg)/$(periodical)/$(periodicalvolume)/$(periodicalitem)
	test -f $(INimg)/$(periodical)/$(periodicalvolume)/$(periodicalitem)/$*.jpg \
	|| curl 'https://api.kramerius.mzk.cz/search/iiif/uuid:$*/full/max/0/default.jpg' \
	> $(INimg)/$(periodical)/$(periodicalvolume)/$(periodicalitem)/$*.jpg


# download images of all pages listed in the issue json (source/json/P/V/I.json), fail when there is nothing to download
define download-issue-images
	@PAGES=$$(jq -r '.response.docs[] | select(.model == "page") | .pid | sub("^uuid:"; "")' $(INjson)/$(UUID_PATH).json); \
	test -n "$$PAGES" || { echo "ERROR: no pages to download for $(UUID_PATH) ($(INjson)/$(UUID_PATH).json)" >&2; exit 1; }; \
	for PAGE in $$PAGES; do \
	  make get-page-image UUID_PATH=$(UUID_PATH)/$$PAGE || exit 1; \
	done
endef

ifeq ($(wildcard $(INimg)/$(UUID_PATH)),)
$(INimg)/$(UUID_PATH): $(INjson)/$(UUID_PATH).json
	$(download-issue-images)
else
$(INimg)/$(UUID_PATH):
	@echo "INFO: images already downloaded for $(UUID_PATH)"
endif

##get-mods## download MODS (BIBLIO_MODS) records of periodicals, volumes and issues downloaded in $(INjson) (override with MODS_PATHS=periodical[/volume[/issue]])
#### MODS files mirror the json structure: $(INmods)/periodical[/volume[/issue]].mods.xml
MODS_JOBS ?= 4
# scan only when get-mods is requested: prerequisites are expanded while parsing, so it would slow down every (recursive) make call
ifneq ($(filter get-mods,$(MAKECMDGOALS)),)
MODS_PATHS ?= $(shell test -d $(INjson) && cd $(INjson) && find . -mindepth 1 -maxdepth 3 -name '*.json' | sed 's@^\./@@;s@\.json$$@@')
endif
# do not pass the (possibly huge) list to the environment of recipes (global "export" above), it exceeds the env variable size limit
unexport MODS_PATHS
get-mods: $(addprefix $(INmods)/, $(addsuffix .mods.xml, $(MODS_PATHS)))
$(INmods)/%.mods.xml:
	mkdir -p $(dir $@)
	curl -sSf 'https://api.kramerius.mzk.cz/search/api/client/v7.0/items/uuid:$(notdir $*)/metadata/mods' -H 'accept: application/xml' \
	> $@.tmp && mv $@.tmp $@ || { rm -f $@.tmp; exit 1; }

##get-periodical-record## search record of the periodical itself (ISSN, ČNB, publishers, place, shelf mark, ...): make $(INjsonPeriodicals)/<periodical-uuid>.json
$(INjsonPeriodicals)/%.json:
	mkdir -p $(INjsonPeriodicals)
	curl -sSf 'https://api.kramerius.mzk.cz/search/api/client/v7.0/search?q=pid:uuid%5C:$*&fl=*&wt=json' -H 'accept: application/json, text/plain, */*' \
	> $@.tmp && mv $@.tmp $@ || { rm -f $@.tmp; exit 1; }

#
uuid2url:
	echo "TODO: not implemented $@"

###### tasks preparation

##prepare-tasks## prepare task lists for processing
prepare-tasks: $(TASKS_ISSUES) $(TASKS_VOLUMES) $(TASKS_PERIODICALS) $(TASKS_TEI_COMPONENTS)

$(TASKS_ISSUES): $(TASKS)
	find $(INjson)  -mindepth 3 -maxdepth 3 -type f -name "*.json" | sed 's@^.*json/\(.*\).json$$@\1@' |sort > $@
$(TASKS_VOLUMES): $(TASKS_ISSUES)
	cut -f1-2 -d\/ $(TASKS_ISSUES) | sort | uniq > $@
$(TASKS_PERIODICALS): $(TASKS_ISSUES)
	cut -f1 -d\/ $(TASKS_ISSUES) | sort | uniq > $@
$(TASKS_TEI_COMPONENTS): $(idMapping) $(TASKS)
	echo "TODO: add a kind of filtering to allow processing only some components (e.g. only some volumes or issues) based on task lists, currently we just process all components for all issues"
	find $(idMapping) -type f -name "*.jsonl" -printf "%P\n" | sed 's/.jsonl$$//'|sort > $@

##$DATAPATCH## Output directory of create-patch-data (default: ./Data-patch-<DATETIME>)
DATAPATCH ?=
##create-patch-data## read component paths (YEAR/ID, as in $(TASKS_TEI_COMPONENTS)) from STDIN and copy their source data from $(DATA) to a new Data-patch-<DATETIME> directory
#### components are resolved to issues via $(DATA)/work/idMapping, the patch directory is processed from prepare-tasks on:
#### cat failed.tasks | make create-patch-data && make DATA=$(CURDIR)/Data-patch-<DATETIME>/ prepare-tasks process-metadata-all ...
create-patch-data:
	@SRC=$(patsubst %/,%,$(DATA))/source; \
	MAP=$(patsubst %/,%,$(DATA))/work/idMapping; \
	PATCH=$${DATAPATCH:-$(CURDIR)/Data-patch-$$(date +%Y%m%d-%H%M%S)}; \
	test -d "$$SRC" || { echo "ERROR: $$SRC does not exist" >&2; exit 1; }; \
	test -e "$$PATCH" && { echo "ERROR: $$PATCH already exists" >&2; exit 1; }; \
	mkdir -p "$$PATCH/source"; \
	sed 's/\.\(xml\|jsonl\)$$//;/^[[:space:]]*$$/d' > "$$PATCH/patch-components.tasks"; \
	while read -r COMP; do \
	  if [ -f "$$MAP/$$COMP.jsonl" ]; then \
	    jq -r 'select(.uuid_path != null) | .uuid_path' "$$MAP/$$COMP.jsonl" | cut -d '/' -f 1-3; \
	  else \
	    echo "WARN: no id mapping for $$COMP ($$MAP/$$COMP.jsonl)" >&2; \
	  fi; \
	done < "$$PATCH/patch-components.tasks" | sort -u > "$$PATCH/patch-issues.uuid"; \
	while IFS=/ read -r P V I; do \
	  for f in json/$$P.json json/$$P/$$V.json json/$$P/$$V/$$I.json json-periodicals/$$P.json txt/$$P/$$V/$$I; do \
	    test -e "$$SRC/$$f" || echo "WARN: missing required $$SRC/$$f" >&2; \
	  done; \
	  for f in json/$$P.json json/$$P/$$V.json json/$$P/$$V/$$I.json json-periodicals/$$P.json \
	           work-uuid/$$P.uuid work-uuid/$$P/$$V.uuid work-uuid/$$P/$$V/$$I.uuid \
	           txt/$$P/$$V/$$I img/$$P/$$V/$$I \
	           mods/$$P.mods.xml mods/$$P/$$V.mods.xml mods/$$P/$$V/$$I.mods.xml; do \
	    if [ -e "$$SRC/$$f" ] && [ ! -e "$$PATCH/source/$$f" ]; then \
	      (cd "$$SRC" && cp -r --parents "$$f" "$$PATCH/source/"); \
	    fi; \
	  done; \
	done < "$$PATCH/patch-issues.uuid"; \
	echo "INFO: $$(wc -l < "$$PATCH/patch-components.tasks") components -> $$(wc -l < "$$PATCH/patch-issues.uuid") issues copied to $$PATCH"; \
	echo "INFO: continue with: make DATA=$$PATCH/ prepare-tasks process-metadata-all ..."


######input data statistics and visualization

visualize-input: stats-copies stats-periodical stats-periodicalvolumesQ stats-periodicalvolumes chart-periodicalvolumes

stats-copies:
	@echo "id_issue\tid_volume\tid_copy\ttitle\tdate\tlanguages\tpages\twords" \
	> DataStats/stats-copies.tsv
	@for file in `find $(INjson)/periodical  -mindepth 2 -maxdepth 2 -type f -name "*.json"`; do \
	jq -r '.response.docs[]|"\(.own_pid_path)\t\(.["root.title"])\t\(.["date.min"] | split("T")[0])\t\(.["languages.facet"])\t\(.["count_page"])\t"' $${file}\
	  | sed "s@/uuid:@\t@g;s/^uuid://" \
	  | while IFS= read -r line; do \
		  words=$$(cat $$(echo "$${line}"|cut -f1,2,3|tr "\t" "/"|sed 's@^@$(INtxt)/@;s@$$@/*.txt@')| wc -w);\
			echo "$${line}$${words}"| tr -d '"[]';\
		done;\
	done \
	>> DataStats/stats-copies.tsv

stats-periodical:
	@TAB=$$(printf '\t'); \
	cat DataStats/stats-copies.tsv | cut -f1,4,7,8 | { read -r header; echo "$$header"; cat | datamash -t"$$TAB" -g 1,2 sum 3 sum 4; } \
	> DataStats/stats-periodical.tsv

stats-periodicalvolumesQ:
	@TAB=$$(printf '\t'); \
	cat DataStats/stats-copies.tsv | awk -F"$$TAB" 'BEGIN { OFS = FS } NR==1{print; next} { split($$5,d,"-"); $$5=d[1]"Q"int((d[2]-1)/3+1); print }' | cut -f1,2,4,5,7,8 | { read -r header; echo "$$header"; cat | datamash -t"$$TAB" -g 1,2,3,4 sum 5 sum 6; } \
	> DataStats/stats-periodicalvolumesQ.tsv

stats-periodicalvolumes:
	@TAB=$$(printf '\t'); \
	cat DataStats/stats-copies.tsv | awk -F"$$TAB" 'BEGIN { OFS = FS } NR==1{print; next} { split($$5,d,"-"); $$5=d[1]; print }' | cut -f1,2,4,5,7,8 | { read -r header; echo "$$header"; cat | datamash -t"$$TAB" -g 1,2,3,4 sum 5 sum 6; } \
	> DataStats/stats-periodicalvolumes.tsv

chart-periodicalvolumes:
	bash ./Scripts/plot-stackedbar.sh -i DataStats/stats-periodicalvolumes.tsv -o DataStats/chart-year-word-issue.png -m words

###### visualizations of intermediate data and results
##visualize-pageXML## visualize pageXML output of OCR as pdf files with original image and detected regions overlayed
visualize-pageXML: $(vizOCRxml)
	for COMP in `find $(idMapping) -type f -name "*.jsonl" -printf "%P\n" | sed 's/.jsonl$$//'| sort`;\
	do \
		echo "creating pdf: $(vizOCRxml)/$$output";\
		python Scripts/pageXML2pdf.py \
		  --images $(INimg) \
			--xml $(xmlOCR)/$${COMP}/ \
			--jsonl $(idMapping)/$${COMP}.jsonl \
			--output $(vizOCRxml)/$${COMP}.pdf;\
	done

##visualize-layout-pageXML## visualize layout pageXML files
visualize-layout-pageXML: $(vizLAYOUTxml)
	for COMP in `find $(idMapping) -type f -name "*.jsonl" -printf "%P\n" | sed 's/.jsonl$$//'| sort`;\
	do \
		echo "INFO: $^/$$COMP";\
		for PAGE in `find $(xmlOCR)/$${COMP} -type f -name "*.xml" -printf "%P\n"| sed 's/.xml$$//'| sort`;\
		do \
		  python Scripts/vizRegions.py \
		    --xml $(xmlOCR)/$${COMP}/$${PAGE}.xml \
			  --output "$^/$${COMP}/$${PAGE}.png";\
			done;\
	done

##visualize-layout-alto## visualize layout ALTO files
visualize-layout-alto: $(vizLAYOUTalto) 
	for COMP in `find $(idMapping) -type f -name "*.jsonl" -printf "%P\n" | sed 's/.jsonl$$//'| sort`;\
	do \
		echo "INFO: $^/$$COMP";\
		for PAGE in `find $(altoOCR)/$${COMP} -type f -name "*.xml" -printf "%P\n"| sed 's/.xml$$//'| sort`;\
		do \
		  python Scripts/vizRegions.py \
		    --alto $(altoOCR)/$${COMP}/$${PAGE}.xml \
			  --output "$^/$${COMP}/$${PAGE}.png";\
			done;\
	done

##visualize-layout-regions## visualize layout regions detected by YOLO as png files with original image and detected regions overlayed
visualize-layout-regions: $(vizLAYOUTregions)
	echo "TODO $@"
	for COMP in `find $(imageRegions) -type f -name "*.jsonl" -printf "%P\n" | sed 's/.jsonl$$//'| sort`;\
	do \
		echo "INFO: $$COMP";\
		mkdir -p $(vizLAYOUTregions)/$$COMP;\
		rm $(vizLAYOUTregions)/$$COMP/*;\
		jq -c 'select(.image.uuid != null) | [.image.uuid, @json] | @tsv' $(imageRegions)/$$COMP.jsonl \
			| sed 's/\\t/\;/;s/^"//;s/"$$//;s/\\"/"/g' | while IFS=';' read -r uuid json; \
			do \
			  echo "$$json" >> "$(vizLAYOUTregions)/$$COMP/$${uuid}.jsonl";\
			done;\
		for PAGE in `find $(vizLAYOUTregions)/$$COMP/ -type f -name "*.jsonl" -printf "%P\n"| sed 's/.jsonl$$//'| sort`;\
		do \
		  python Scripts/vizRegions.py \
		    --jsonl $(vizLAYOUTregions)/$$COMP/$${PAGE}.jsonl \
			  --output "$^/$${COMP}/$${PAGE}.png";\
			rm $(vizLAYOUTregions)/$$COMP/$${PAGE}.jsonl;\
		done;\
	done

##visualize-layout-merge## visualize layout merge files as png files with original image and detected regions overlayed
visualize-layout-merge: $(vizLAYOUTmerge)
	for COMP in `find $(idMapping) -type f -name "*.jsonl" -printf "%P\n" | sed 's/.jsonl$$//'| sort`;\
	do \
		echo "INFO: $^/$$COMP";\
		mkdir -p $^/$$COMP;\
		jq -cr 'select(.uuid != null) | [.uuid, .uuid_path] | @tsv' "$(idMapping)/$${COMP}.jsonl" \
		  | tr "\t" ","\
			| while IFS=',' read -r UUID UUID_PATH; \
	  do\
			echo "UUID=$${UUID}";\
			echo "UUID_PATH=$${UUID_PATH}";\
			python Scripts/vizMerge.py \
		    --background $(INimg)/$${UUID_PATH}.jpg \
			  --output "$^/$${COMP}/$${UUID}.jpg" \
				$(vizLAYOUTregions)/$${COMP}/$${UUID}.png \
				$(vizLAYOUTxml)/$${COMP}/$${UUID}.png \
				$(vizLAYOUTalto)/$${COMP}/$${UUID}.png;\
			done;\
	done

##visualize-tei## visualize TEI files as pdf files with original image and detected regions overlayed
visualize-tei: $(vizTEI)
	echo "TODO $@"	
	for COMP in `find $(TEI) -mindepth 2 -type f -name "*.xml" -printf "%P\n" | sed 's/.xml$$//'| sort`;\
	do \
		echo "creating pdf: $(vizTEI)/$$COMP";\
		PYTHONPATH=Scripts python -m tei2pdf.main \
		  --tei $(TEI)/$${COMP}.xml \
			--output $(vizTEI)/$${COMP}.pdf\
			--cache $(CACHE)/tei2pdf/$${COMP};\
	done

visualize-tei4poster:
	@echo "INFO: creating poster visualization of TEI files"
	@mkdir -p $(VIZ)/poster
	@for COMP in `find $(TEI) -mindepth 2 -type f -name "*.xml" -printf "%P\n" | sed 's/.xml$$//'| sort`;\
	do \
		echo "creating poster pdf: $(VIZ)/poster/$$COMP";\
		PYTHONPATH=Scripts python -m tei2pdf.main \
		  --tei $(TEI)/$${COMP}.xml \
			--output $(VIZ)/poster/$${COMP}.pdf\
			--cache $(CACHE)/tei2pdf/$${COMP} \
			--profile poster;\
	done

##visualize-layoutAnalysis## visualize layout analysis (columns, separators, blocks, reading order, paragraphs and their flow, text) as pdf with the original images (expecting UUID_PATH)
visualize-layoutAnalysis: $(JSONissues)/$(UUID_PATH).json $(vizLAYOUTanalysis)
	$(call for-each-component,mkdir -p $(vizLAYOUTanalysis)/$$(dirname $$CP) && python $(LAYOUT_ANALYSIS_SCRIPTS)/viz_pdf.py \
	  --results $(layoutAnalysis)/$$CP --images $(INimg)/$$IUP --title "$$ID – layout analysis" \
	  -o $(vizLAYOUTanalysis)/$$CP.pdf)

##visualize-layoutAnalysis-all## visualize-layoutAnalysis for all issues from the task list (prepare-tasks)
visualize-layoutAnalysis-all: $(TASKS_ISSUES)
	cat $(TASKS_ISSUES) | xargs -I {} $(MAKE) visualize-layoutAnalysis UUID_PATH={} SAMPLE=$(SAMPLE)

##visualize-tei-layout## render TEI/text + TEI/facs as pdf preserving the page layout, with article/paragraph frames and reading order arrows (no images needed)
visualize-tei-layout: $(vizTEIlayout)
	for COMP in `find $(TEItext) -mindepth 2 -type f -name "*.xml" -printf "%P\n" | sed 's/.xml$$//'| sort`;\
	do \
		echo "creating pdf: $(vizTEIlayout)/$$COMP.pdf";\
		mkdir -p $(vizTEIlayout)/$$(dirname $$COMP);\
		python $(LAYOUT_ANALYSIS_SCRIPTS)/tei2pdf.py \
		  --text $(TEItext)/$${COMP}.xml \
		  --facs $(TEIfacs)/$${COMP}.xml \
		  -o $(vizTEIlayout)/$${COMP}.pdf || exit 1;\
	done

###### process metadata

##process-metadata-all## process metadata for all volumes based on task list prepared by prepare-tasks
process-metadata-all: $(TASKS_VOLUMES)
	cat $(TASKS_VOLUMES) | xargs -I {} make process-metadata UUID_PATH={} SAMPLE=$(SAMPLE)
process-metadata: $(INjson)/$(UUID_PATH).json inputJsonMerge input2outputMapping inputJson2teiHeader 


##inputJsonMerge## merge issues and page json files, add volume (.volume) and periodical (.periodical) records
inputJsonMerge: $(INjson)/$(UUID_PATH).json $(INjson)/$(periodical).json $(INjsonPeriodicals)/$(periodical).json $(JSONissues)
ifeq ($(UUID_PATH_LEVEL),1)
	@echo "INFO: processing volume $(UUID_PATH)"
	mkdir -p $(JSONissues)/$(UUID_PATH)
	jq -c '.response.docs[]' $< | while read -r obj; \
	do \
	  pid=$$(echo "$$obj" | jq -r '.pid'| sed "s/^uuid://") ;\
	  pages_file="$(INjson)/$(UUID_PATH)/$${pid}.json" ;\
	  if [ -f "$$pages_file" ]; \
		then \
	    obj=$$(echo "$$obj" | jq --slurpfile pages "$$pages_file" \
	      --slurpfile volumes "$(INjson)/$(periodical).json" \
	      --slurpfile periodical "$(INjsonPeriodicals)/$(periodical).json" \
	      --arg volume_pid "uuid:$(periodicalvolume)" \
	      '.pages = $$pages[0].response.docs | .volume = ($$volumes[0].response.docs[] | select(.pid == $$volume_pid)) | .periodical = $$periodical[0].response.docs[0]') ;\
	    echo "$$obj" | jq '.' > "$(JSONissues)/$(UUID_PATH)/$${pid}.json" ;\
		  echo "INFO: saving $(JSONissues)/$(UUID_PATH)/$${pid}.json" ;\
	  fi ;\
	done
else
	@echo "ERROR: invalid UUID_PATH level - expecting volume level: periodical-uuid/volume-uuid\n"
endif

##inputJson2idMapping## create mapping of page UUIDs to page order in volume
input2outputMapping: $(INjson)/$(UUID_PATH).json $(idMapping)
	@echo "INFO: creating id mapping for $(UUID_PATH) in $(idMapping)"
	$(PERL) -I Scripts/lib Scripts/idMapping.pl \
										 --input-base-dir $(JSONissues) \
										 --input-uuid-path "$(UUID_PATH)" \
										 --output-dir $(idMapping)


##inputJson2teiHeader## json metadata to TEI/teiHeader (expecting UUID_PATH_LEVEL>0)
inputJson2teiHeader: $(INjson)/$(UUID_PATH).json $(TEIheader)
	@echo "INFO: creating TEI header for $(UUID_PATH) in $(TEIheader)"
	$(PERL) -I Scripts/lib Scripts/json2teiHeader.pl \
										 --input-base-dir $(JSONissues) \
										 --input-uuid-path "$(UUID_PATH)" \
										 --output-dir $(TEIheader)

###### process data (img --> text --> TEI with facs and text)

$(TASKS) $(JSONissues) $(idMapping) $(xmlOCR) $(altoOCR) $(vizOCRxml) $(vizLAYOUTxml) $(vizLAYOUTalto) $(vizLAYOUTregions) $(vizLAYOUTmerge) $(vizTEI) $(imageRegions) $(TEI) $(TEIANA) $(TEItext) $(TEItext_cleaned) $(TEIheader) $(TEItextANA) $(UDPIPE) $(NAMETAG) $(LOGDIR) $(TEItextTT) $(separators) $(layoutAnalysis) $(vizLAYOUTanalysis) $(vizTEIlayout) $(TEIfacs):
	mkdir -p $@


##


download-imgs: _test-level-2-$(UUID_PATH_LEVEL) $(INjson)/$(UUID_PATH).json
	$(download-issue-images)

delete-imgs: _test-level-2-$(UUID_PATH_LEVEL)
ifeq ($(SAMPLE),1)
	@echo "INFO: skipping deletion of images for $(UUID_PATH) because SAMPLE mode is active"
else
	@ echo "INFO: deleting images for $(UUID_PATH)"
	@ls $(INimg)/$(UUID_PATH)/*.jpg | xargs -I {} echo "INFO: deleting {}"
	@rm $(INimg)/$(UUID_PATH)/*.jpg
endif

download-imgs-process-data-delete-imgs: $(INjson)/$(UUID_PATH).json download-imgs process-data  delete-imgs



# Variables assuming they are passed or defined earlier

slurm-img2tei:
	@mkdir -p logs/slurm
	@# Count total lines in the file
	@TOTAL_TASKS=$$(wc -l < $(TASKS_ISSUES) | tr -d ' '); \
	$(SLURM_ARRAY_N_SH); \
	LAST_TASK=$$(python3 -c "print(min($$TOTAL_TASKS, $(SLURM_ARRAY_START) + $$N - 1) - $(SLURM_ARRAY_START) + 1)"); \
	echo "INFO: submitting task lines $(SLURM_ARRAY_START)..$$(( $(SLURM_ARRAY_START) + LAST_TASK - 1 )) of $$TOTAL_TASKS (next: SLURM_ARRAY_START=$$(( $(SLURM_ARRAY_START) + LAST_TASK )))"; \
	sbatch $(SBATCH_EXCLUDE) --array=1-$$LAST_TASK%$(SLURM_MAX_CONCURRENT) \
	       --export=DEVICE=gpu,PERO_OCR_MODEL_CONFIG=Models/$(PERO_OCR_MODEL_NAME)/config.ini,TASKS_FILE=$(TASKS_ISSUES),SLURM_START=$(SLURM_ARRAY_START),SAMPLE=$(SAMPLE),MAKEFILE_TARGET=download-imgs-process-data-delete-imgs \
	       Scripts/slurm_submit_process.sh

# this currently does not downloiad images, because we assume they are already downloaded, but it can be modified to do so if needed
slurm-img2tei-byPath:
	@mkdir -p logs/slurm
	@# Count total lines in the file
	@TOTAL_TASKS=$$(wc -l < $(TASKS_TEI_COMPONENTS) | tr -d ' '); \
	$(SLURM_ARRAY_N_SH); \
	LAST_TASK=$$(python3 -c "print(min($$TOTAL_TASKS, $(SLURM_ARRAY_START) + $$N - 1) - $(SLURM_ARRAY_START) + 1)"); \
	echo "INFO: submitting task lines $(SLURM_ARRAY_START)..$$(( $(SLURM_ARRAY_START) + LAST_TASK - 1 )) of $$TOTAL_TASKS (next: SLURM_ARRAY_START=$$(( $(SLURM_ARRAY_START) + LAST_TASK )))"; \
	sbatch $(SBATCH_EXCLUDE) --array=1-$$LAST_TASK%$(SLURM_MAX_CONCURRENT) \
	       --export=DEVICE=gpu,PERO_OCR_MODEL_CONFIG=Models/$(PERO_OCR_MODEL_NAME)/config.ini,VAR_NAME=COMPONENT_PATH,TASKS_FILE=$(TASKS_TEI_COMPONENTS),SLURM_START=$(SLURM_ARRAY_START),SAMPLE=$(SAMPLE),MAKEFILE_TARGET=process-data-byPath \
	       Scripts/slurm_submit_process.sh

##slurm-layout2tei-byPath## like slurm-img2tei-byPath but on CPU nodes: only layout analysis + TEI (+ separators if missing), no OCR
#### components with incomplete OCR or missing imageRegions FAIL (see logs/PressMint-CZ.slurm.log): process them with slurm-img2tei-byPath
#### SLURM_CPU_MEM (default 4G) memory per task
SLURM_CPU_MEM ?= 4G
slurm-layout2tei-byPath:
	@mkdir -p logs/slurm
	@TOTAL_TASKS=$$(wc -l < $(TASKS_TEI_COMPONENTS) | tr -d ' '); \
	$(SLURM_ARRAY_N_SH); \
	LAST_TASK=$$(python3 -c "print(min($$TOTAL_TASKS, $(SLURM_ARRAY_START) + $$N - 1) - $(SLURM_ARRAY_START) + 1)"); \
	echo "INFO: submitting task lines $(SLURM_ARRAY_START)..$$(( $(SLURM_ARRAY_START) + LAST_TASK - 1 )) of $$TOTAL_TASKS (next: SLURM_ARRAY_START=$$(( $(SLURM_ARRAY_START) + LAST_TASK )))"; \
	sbatch $(SBATCH_EXCLUDE) --array=1-$$LAST_TASK%$(SLURM_MAX_CONCURRENT) \
	       --partition=cpu-troja,cpu-ms --gres=none --cpus-per-task=1 --mem=$(SLURM_CPU_MEM) \
	       --job-name=PressMint-layout \
	       --export=DEVICE=cpu,VAR_NAME=COMPONENT_PATH,TASKS_FILE=$(TASKS_TEI_COMPONENTS),SLURM_START=$(SLURM_ARRAY_START),SAMPLE=$(SAMPLE),MAKEFILE_TARGET=layout2tei-byPath \
	       Scripts/slurm_submit_process.sh

##process-data-all## process data for all issues (img->text-->TEI) based on task list prepared by prepare-tasks
process-data-all: $(TASKS_ISSUES)
	cat $(TASKS_ISSUES) | xargs -I {} make process-data UUID_PATH={} SAMPLE=$(SAMPLE)
##process-data## img -> pageXML (OCR) + imageRegions (YOLO) + separators -> layoutAnalysis -> TEI/text + TEI/facs
process-data: $(INjson)/$(UUID_PATH).json inputImg2pageXML inputImg2imageRegions inputImg2separators pageXML2layoutAnalysis layoutAnalysis2teiFacsText

ifdef COMPONENT_PATH
process-data-byPath: $(TEItext)/$(COMPONENT_PATH).xml
else
process-data-byPath:
	@echo "ERROR: COMPONENT_PATH is not defined, cannot process data by path"
endif

##layout2tei-byPath## COMPONENT_PATH: layout analysis + TEI/text + TEI/facs from existing OCR and imageRegions (no OCR, no GPU)
#### separators are detected if missing; skipped if TEI/text already exists
ifdef COMPONENT_PATH
layout2tei-byPath:
	@test -f $(TEItext)/$(COMPONENT_PATH).xml && { echo "INFO: skipping $(COMPONENT_PATH), TEI text exists"; exit 0; }; \
	test -d $(xmlOCR)/$(COMPONENT_PATH) || { echo "ERROR: no OCR for $(COMPONENT_PATH), use process-data-byPath" >&2; exit 1; }; \
	test -z "$(strip $(OCR_MISSING_PAGES))" || { echo "ERROR: incomplete OCR for $(COMPONENT_PATH) (pages: $(strip $(OCR_MISSING_PAGES))), use process-data-byPath" >&2; exit 1; }; \
	test -f $(imageRegions)/$(COMPONENT_PATH).jsonl || { echo "ERROR: no imageRegions for $(COMPONENT_PATH), use process-data-byPath" >&2; exit 1; }; \
	$(MAKE) --no-print-directory $(TEItext)/$(COMPONENT_PATH).xml COMPONENT_PATH=$(COMPONENT_PATH) SAMPLE=$(SAMPLE)
else
layout2tei-byPath:
	@echo "ERROR: COMPONENT_PATH is not defined" >&2; exit 1
endif

##layoutAnalysis2teiFacsText-all## (re)create separators, layout analysis and TEI for all issues from existing OCR and imageRegions
layoutAnalysis2teiFacsText-all: $(TASKS_ISSUES)
	cat $(TASKS_ISSUES) | xargs -I {} make inputImg2separators pageXML2layoutAnalysis layoutAnalysis2teiFacsText UUID_PATH={} SAMPLE=$(SAMPLE)

# run $(1) for every TEI component (issue) of UUID_PATH; in $(1) use $$CP (component path YEAR/ID),
# $$ID (component id) and $$IUP (uuid path of the issue = image directory in $(INimg))
define for-each-component
CPS=$$($(PERL) -I Scripts/lib Scripts/uuid2componentPath.pl \
  --input-base-dir $(JSONissues) \
  --input-uuid-path "$(UUID_PATH)") || exit 1; \
  test -n "$$CPS" || { echo "ERROR: no TEI component found for $(UUID_PATH)" >&2; exit 1; }; \
  for CP in $$CPS; do \
    ID=$$(basename "$$CP"); \
    IUP=$$(jq -r 'select(.uuid_path != null) | .uuid_path' $(idMapping)/$$CP.jsonl | head -n 1 | cut -d '/' -f 1-3); \
    echo "INFO: $@ $$CP ($$IUP)"; \
    $(1) || exit 1; \
  done
endef

##inputImg2pageXML## OCR original images to pageXML
inputImg2pageXML: $(JSONissues)/$(UUID_PATH).json $(xmlOCR) setup-pero-ocr $(PERO_OCR_MODEL_CONFIG)
	$(PERL) -I Scripts/lib Scripts/runOCR.pl \
										 --input-file-suffix ".jpg" \
										 --input-img-dir $(INimg) \
										 --input-base-dir $(JSONissues) \
										 --input-uuid-path "$(UUID_PATH)" \
										 --model $(PERO_OCR_MODEL_CONFIG) \
										 --device $(PERO_OCR_DEVICE) \
										 --output-xml-dir $(xmlOCR) \
										 --output-alto-dir $(altoOCR)


# pages of the component (idMapping) without OCR output: OCR is (re)run when the directory
# is missing or incomplete (e.g. an interrupted job of the old pipeline)
ifdef COMPONENT_PATH
OCR_MISSING_PAGES := $(shell test -f $(idMapping)/$(COMPONENT_PATH).jsonl \
  && jq -r 'select(.uuid != null) | .uuid' $(idMapping)/$(COMPONENT_PATH).jsonl \
  | while read -r u; do test -f $(xmlOCR)/$(COMPONENT_PATH)/$$u.xml || echo $$u; done)
endif
ifneq ($(wildcard $(xmlOCR)/$(COMPONENT_PATH))$(if $(strip $(OCR_MISSING_PAGES)),,ok),$(xmlOCR)/$(COMPONENT_PATH)ok)
# not $(INimg)/$(UUID_PATH) as prerequisite: the directory may exist without images (deleted after OCR);
# FORCE: an existing but incomplete directory is not up to date
$(xmlOCR)/$(COMPONENT_PATH): $(JSONissues)/$(UUID_PATH).json $(PERO_OCR_MODEL_CONFIG) FORCE
	@echo "INFO: running OCR for $(COMPONENT_PATH) ($(UUID_PATH)), pages without pageXML: $(or $(strip $(OCR_MISSING_PAGES)),all)"
	$(download-issue-images)
	$(PERL) -I Scripts/lib Scripts/runOCR.pl \
										 --input-file-suffix ".jpg" \
										 --input-img-dir $(INimg) \
										 --input-base-dir $(JSONissues) \
										 --input-uuid-path "$$UUID_PATH" \
										 --model $(PERO_OCR_MODEL_CONFIG) \
										 --device $(PERO_OCR_DEVICE) \
										 --output-xml-dir $(xmlOCR) \
										 --output-alto-dir $(altoOCR)
else
$(xmlOCR)/$(COMPONENT_PATH): 
	@echo "INFO: skipping OCR for $(COMPONENT_PATH) ($(UUID_PATH)) because output already exists"
endif

##inputImg2imageRegions## detect and classify regions in original images using YOLO model
inputImg2imageRegions: $(JSONissues)/$(UUID_PATH).json $(imageRegions) $(YOLO_MODEL)
	$(PERL) -I Scripts/lib Scripts/runImageRegionsDetection.pl \
										 --input-img-dir $(INimg) \
										 --input-base-dir $(JSONissues) \
										 --input-uuid-path "$(UUID_PATH)" \
										 --model $(YOLO_MODEL) \
										 --device $(DEVICE) \
										 --output-dir $(imageRegions)

ifeq ($(wildcard $(imageRegions)/$(COMPONENT_PATH).jsonl),)
$(imageRegions)/$(COMPONENT_PATH).jsonl: $(INimg)/$(UUID_PATH) $(JSONissues)/$(UUID_PATH).json $(YOLO_MODEL)
	@echo "INFO: running region detection for $(COMPONENT_PATH) ($(UUID_PATH))"
	$(PERL) -I Scripts/lib Scripts/runImageRegionsDetection.pl \
										 --input-img-dir $(INimg) \
										 --input-base-dir $(JSONissues) \
										 --input-uuid-path "$$UUID_PATH" \
										 --model $(YOLO_MODEL) \
										 --device $(DEVICE) \
										 --output-dir $(imageRegions)
else
$(imageRegions)/$(COMPONENT_PATH).jsonl:
	@echo "INFO: skipping region detection for $(COMPONENT_PATH) ($(UUID_PATH)) because output already exists"
endif

##inputImg2separators## detect horizontal separator lines (rules) in original images
#### rules spanning more than one column split the page into sections (e.g. feuilleton below a rule)
#### missing page images are downloaded first (the old pipeline deleted them after OCR, keeping the directory)
inputImg2separators: $(JSONissues)/$(UUID_PATH).json $(separators)
	$(call for-each-component,$(MAKE) download-imgs UUID_PATH=$$IUP \
	  && python $(LAYOUT_ANALYSIS_SCRIPTS)/detect_rules.py -i $(INimg)/$$IUP -o $(separators)/$$CP)

##pageXML2layoutAnalysis## combine OCR lines (pageXML), YOLO regions and separators: columns, blocks, paragraphs, reading order, paragraph flow across columns/pages
#### reading order is verified by word division (hyphenated words) at block boundaries, see Scripts/layoutAnalysis/POZNAMKY.md
pageXML2layoutAnalysis: $(JSONissues)/$(UUID_PATH).json $(layoutAnalysis)
	$(call for-each-component,python $(LAYOUT_ANALYSIS_SCRIPTS)/analyze_layout.py \
	  --order $(idMapping)/$$CP.jsonl --xml $(xmlOCR)/$$CP --yolo $(imageRegions)/$$CP.jsonl \
	  --rules $(separators)/$$CP -o $(layoutAnalysis)/$$CP)

##layoutAnalysis2teiFacsText## layout analysis to TEI/text (div/head/p, pb/cb/lb) and TEI/facs (surface/zone)
#### front/div[@type=banner] (masthead of the first page, if detected), flat body/div: article, feuilleton (text below a rule), back/div: advertisement; no fw, paragraphs flow over cb/pb, unique ids checked
layoutAnalysis2teiFacsText: $(JSONissues)/$(UUID_PATH).json $(TEItext) $(TEIfacs)
	$(call for-each-component,python $(LAYOUT_ANALYSIS_SCRIPTS)/analysis2tei.py \
	  --results $(layoutAnalysis)/$$CP --tei-id $$ID \
	  --text $(TEItext)/$$CP.xml --facs $(TEIfacs)/$$CP.xml)

ifeq ($(wildcard $(separators)/$(COMPONENT_PATH)),)
# not $(INimg)/$(UUID_PATH) as prerequisite: the directory may exist without images (deleted after OCR);
# download-issue-images fetches only the missing pages
$(separators)/$(COMPONENT_PATH): $(INjson)/$(UUID_PATH).json
	@echo "INFO: detecting separators for $(COMPONENT_PATH) ($(UUID_PATH))"
	$(download-issue-images)
	python $(LAYOUT_ANALYSIS_SCRIPTS)/detect_rules.py -i $(INimg)/$(UUID_PATH) -o $@
else
$(separators)/$(COMPONENT_PATH):
	@echo "INFO: skipping separator detection for $(COMPONENT_PATH) because output already exists"
endif

ifeq ($(wildcard $(layoutAnalysis)/$(COMPONENT_PATH)/flow.json),)
$(layoutAnalysis)/$(COMPONENT_PATH)/flow.json: $(xmlOCR)/$(COMPONENT_PATH) $(imageRegions)/$(COMPONENT_PATH).jsonl $(separators)/$(COMPONENT_PATH) $(idMapping)/$(COMPONENT_PATH).jsonl
	@echo "INFO: layout analysis for $(COMPONENT_PATH)"
	python $(LAYOUT_ANALYSIS_SCRIPTS)/analyze_layout.py \
	  --order $(idMapping)/$(COMPONENT_PATH).jsonl --xml $(xmlOCR)/$(COMPONENT_PATH) \
	  --yolo $(imageRegions)/$(COMPONENT_PATH).jsonl --rules $(separators)/$(COMPONENT_PATH) \
	  -o $(layoutAnalysis)/$(COMPONENT_PATH)
else
$(layoutAnalysis)/$(COMPONENT_PATH)/flow.json:
	@echo "INFO: skipping layout analysis for $(COMPONENT_PATH) because output already exists"
endif

ifeq ($(wildcard $(TEItext)/$(COMPONENT_PATH).xml),)
$(TEItext)/$(COMPONENT_PATH).xml: $(layoutAnalysis)/$(COMPONENT_PATH)/flow.json
	@echo "INFO: creating TEI text and facs for $(COMPONENT_PATH)"
	python $(LAYOUT_ANALYSIS_SCRIPTS)/analysis2tei.py \
	  --results $(layoutAnalysis)/$(COMPONENT_PATH) --tei-id $(notdir $(COMPONENT_PATH)) \
	  --text $(TEItext)/$(COMPONENT_PATH).xml --facs $(TEIfacs)/$(COMPONENT_PATH).xml
else
$(TEItext)/$(COMPONENT_PATH).xml:
	@echo "INFO: skipping TEI text creation for $(COMPONENT_PATH) because output already exists"
endif

###### [DEPRECATED] targets

##textRegions2teiFacsText## [DEPRECATED] replaced by inputImg2separators + pageXML2layoutAnalysis + layoutAnalysis2teiFacsText
#### merge region detection and ocr output to TEI documents (Scripts/textRegions2teiFacsText)
#### this also attempts to determine correct reading order of text regions based on pageXML reading order and detected regions, but this is not perfect and can be improved in the future
#### TODO: add some article segmentation based on detected regions and reading order, currently we just put all text regions in one big text body
textRegions2teiFacsText:
	 $(PERL) -I Scripts/lib Scripts/uuid2componentPath.pl \
										 --input-base-dir $(JSONissues) \
										 --input-uuid-path "$(UUID_PATH)" \
	  | PYTHONPATH=Scripts python -m textRegions2teiFacsText.main \
		    --ocr-xml-dir "$(xmlOCR)" \
				--regions-dir "$(imageRegions)" \
				--page-order-dir "$(idMapping)" \
				--output-facs-dir "$(TEIfacs)" \
				--output-text-dir "$(TEItext)"


#### [DEPRECATED] the COMPONENT_PATH rule $(TEItext)/$(COMPONENT_PATH).xml (process-data-byPath) now uses layoutAnalysis instead of textRegions2teiFacsText

##textRegions2teiFacsText-all## [DEPRECATED] replaced by layoutAnalysis2teiFacsText-all
textRegions2teiFacsText-all: $(TASKS_ISSUES)
	cat $(TASKS_ISSUES) | xargs -I {} make textRegions2teiFacsText UUID_PATH={} SAMPLE=$(SAMPLE)

##DEVprocess-data-all## [DEPRECATED] development variant of process-data-all without OCR, replaced by layoutAnalysis2teiFacsText-all
DEVprocess-data-all: $(TASKS_ISSUES)
	cat $(TASKS_ISSUES) | xargs -I {} make DEVprocess-data UUID_PATH={} SAMPLE=$(SAMPLE)
##DEVprocess-data## [DEPRECATED] uses textRegions2teiFacsText
DEVprocess-data: $(INjson)/$(UUID_PATH).json inputImg2imageRegions textRegions2teiFacsText

##inputTxt2teiText## [DEPRECATED] original text to TEI/text (expecting UUID_PATH_LEVEL>0)
inputTxt2teiText: $(INjson)/$(UUID_PATH).json $(TEItext)
	$(PERL) -I Scripts/lib Scripts/text2teiText.pl \
										 --input-format "txt" \
										 --input-file-suffix ".txt" \
										 --input-text-dir $(INtxt) \
										 --input-base-dir $(JSONissues) \
										 --input-uuid-path "$(UUID_PATH)" \
										 --output-dir $(TEItext)






##teiText2teiTextCleaned## [DEPRECATED] this target should be deprecated because it removes linking between lines in text and facs
teiText2teiTextCleaned: $(TEItext_cleaned)
	find $(TEItext) -type f -name "*.xml"  -printf "%P\n" | xargs -I {} $(SAXON) outFile=$</{} -xsl:Scripts/remove-lb.xsl $(TEItext)/{}

# [DEPRECATED]
### annotate TEI/text
##teiText2teiTextAnaUD## [DEPRECATED] annotate TEI/text with UDPipe (lemmatization, POS tagging, dependency parsing)
teiText2teiTextAnaUD: $(UDPIPE)
	find $(TEItext_cleaned) -type f -printf "%P\n" |sort > $(UDPIPE).fl
	$(PERL) -I Scripts/resources/lib Scripts/resources/udpipe2/udpipe2.pl --colon2underscore \
	                               $(TOKEN) \
	                               --model "cs:czech-pdtc-ud-2.17-251125" \
	                               --elements "p,head" \
	                               --debug \
																 --use-xpos \
	                               --no-space-in-punct \
	                               --try2continue-on-error \
	                               --filelist $(UDPIPE).fl \
	                               --input-dir $(TEItext_cleaned) \
	                               --output-dir $(UDPIPE)
# [DEPRECATED]
##teiText2teiTextAnaNER## [DEPRECATED] annotate TEI/text with NameTag (named entity recognition)
teiText2teiTextAnaNER: $(NAMETAG)
	find $(UDPIPE) -type f -printf "%P\n" |sort > $(NAMETAG).fl
	$(PERL) -I Scripts/resources/lib Scripts/resources/nametag2/nametag2.pl \
	                                 $(TOKEN) \
																	 --debug \
	                                 --model "cs:nametag3-czech-cnec2.0-240830" \
																	 --cnec2conll2003 \
	                                 --filelist $(NAMETAG).fl \
	                                 --input-dir $(UDPIPE) \
	                                 --output-dir $(NAMETAG)
###### Linguistic annotation of TEI documents

##process-annotation-all## process annotation for all issues based on task list prepared by prepare-tasks
process-annotation-all: teiText2tt TT2teiANA

##clean-annotation-all## remove annotation results (work/tei-text.TT, work/tei-text.ana and their .fl file lists), e.g. before re-annotating regenerated TEItext
#### teiText2tt skips files that are already annotated and tei-text.TT.fl is not rebuilt while it exists, so a new TEItext needs this first
clean-annotation-all:
	@test -n "$(strip $(WORK))" -a -d "$(WORK)" || { echo "ERROR: WORK directory '$(WORK)' does not exist" >&2; exit 1; }
	@echo "INFO: removing annotation results in $(WORK)"
	rm -rf "$(TEItextTT)" "$(TEItextANA)"
	rm -f "$(TEItextTT).fl" "$(TEItextANA).fl"

##$PATCH_ADS_DIRS## directories patched by patch-advertisment-location (missing ones are skipped)
PATCH_ADS_DIRS ?= $(TEItext) $(TEItextTT) $(TEItextANA)
##$PATCH_JOBS## number of parallel worker processes of patch-advertisment-location (0 = all CPUs; the slurm wrapper uses the allocated CPUs)
PATCH_JOBS ?= 4
##patch-advertisment-location## move div[@type=advertisement] from text/body to text/back (<front><body><back>) in existing TEI files of $(PATCH_ADS_DIRS)
#### in place, only changed files are rewritten, safe to run repeatedly (new analysis2tei.py output has ads in back already)
#### files are processed by $(PATCH_JOBS) parallel processes
#### do not run while annotation is running (a file being written by flexipipe could be overwritten), afterwards rebuild dist: make process-build
patch-advertisment-location:
	@for d in $(PATCH_ADS_DIRS); do \
	  if [ -d "$$d" ]; then \
	    echo "INFO: patching advertisement location in $$d"; \
	    python3 Scripts/layoutAnalysis/ads2back.py -j $(PATCH_JOBS) "$$d" || exit 1; \
	  else \
	    echo "INFO: skipping missing $$d"; \
	  fi; \
	done

##$SLURM_PATCH_CPUS## CPUs (= parallel processes) of slurm-patch-advertisment-location
SLURM_PATCH_CPUS ?= 16
##slurm-patch-advertisment-location## submit patch-advertisment-location as ONE slurm job on a cpu node with $(SLURM_PATCH_CPUS) parallel processes
#### the work is I/O bound (parse + rewrite of files on shared disk), more CPUs than ~16-32 rarely help
#### logs: logs/slurm/patch-ads_<jobid>.out/.err, start/end in logs/PressMint-CZ.slurm.log
slurm-patch-advertisment-location:
	@mkdir -p logs/slurm
	sbatch $(SBATCH_EXCLUDE) --job-name=PressMint-patch-ads \
	       --partition=cpu-troja,cpu-ms \
	       --gres=none \
	       --cpus-per-task=$(SLURM_PATCH_CPUS) \
	       --mem=$$(( $(SLURM_PATCH_CPUS) / 2 + 4 ))G \
	       --output=logs/slurm/patch-ads_%j.out \
	       --error=logs/slurm/patch-ads_%j.err \
	       --wrap='echo "$$(date +%Y-%m-%dT%T) START patch-ads $$SLURM_JOB_ID $$(hostname)" >> logs/PressMint-CZ.slurm.log; \
	               make patch-advertisment-location SAMPLE=$(SAMPLE) DATA=$(DATA) PATCH_JOBS=$${SLURM_CPUS_PER_TASK:-$(SLURM_PATCH_CPUS)} $(if $(filter command line,$(origin PATCH_ADS_DIRS)),PATCH_ADS_DIRS="$(PATCH_ADS_DIRS)"); RC=$$?; \
	               echo "$$(date +%Y-%m-%dT%T) DONE patch-ads $$SLURM_JOB_ID $$(hostname) exit=$$RC" >> logs/PressMint-CZ.slurm.log; \
	               exit $$RC'

##slurm-process-annotation-all## submit process-annotation-all as ONE slurm job (sequential, no job array) on a cpu node
#### logs: logs/slurm/annotation_<jobid>.out/.err, start/end in logs/PressMint-CZ.slurm.log
slurm-process-annotation-all:
	@mkdir -p logs/slurm
	sbatch $(SBATCH_EXCLUDE) --job-name=PressMint-annotation \
	       --partition=cpu-troja,cpu-ms \
	       --gres=none \
	       --cpus-per-task=4 \
	       --mem=16G \
	       --output=logs/slurm/annotation_%j.out \
	       --error=logs/slurm/annotation_%j.err \
	       --wrap='echo "$$(date +%Y-%m-%dT%T) START annotation $$SLURM_JOB_ID $$(hostname)" >> logs/PressMint-CZ.slurm.log; \
	               make check-prereq && make process-annotation-all SAMPLE=$(SAMPLE) DATA=$(DATA) ANNOT_JOBS=$(ANNOT_JOBS); RC=$$?; \
	               echo "$$(date +%Y-%m-%dT%T) DONE annotation $$SLURM_JOB_ID $$(hostname) exit=$$RC" >> logs/PressMint-CZ.slurm.log; \
	               exit $$RC'

##slurm-TT2teiANA-all## submit TT2teiANA (TEItextTT -> TEItextANA, no annotation services) as ONE slurm job on a cpu node, $(ANNOT_JOBS) files in parallel
#### not annotated files are skipped with WARN; logs: logs/slurm/TT2teiANA_<jobid>.out/.err, start/end in logs/PressMint-CZ.slurm.log
#### make slurm-TT2teiANA-all DATA=Data/ ANNOT_JOBS=8
slurm-TT2teiANA-all:
	@mkdir -p logs/slurm
	sbatch $(SBATCH_EXCLUDE) --job-name=PressMint-TT2teiANA \
	       --partition=cpu-troja,cpu-ms \
	       --gres=none \
	       --cpus-per-task=$(ANNOT_JOBS) \
	       --mem=$$(( $(ANNOT_JOBS) * 2 + 4 ))G \
	       --output=logs/slurm/TT2teiANA_%j.out \
	       --error=logs/slurm/TT2teiANA_%j.err \
	       --wrap='echo "$$(date +%Y-%m-%dT%T) START TT2teiANA $$SLURM_JOB_ID $$(hostname)" >> logs/PressMint-CZ.slurm.log; \
	               make TT2teiANA SAMPLE=$(SAMPLE) DATA=$(DATA) ANNOT_JOBS=$(ANNOT_JOBS); RC=$$?; \
	               echo "$$(date +%Y-%m-%dT%T) DONE TT2teiANA $$SLURM_JOB_ID $$(hostname) exit=$$RC" >> logs/PressMint-CZ.slurm.log; \
	               exit $$RC'


$(TEItextTT).fl: $(TEItextTT)
	find $(TEItext) -type f -name "*.xml"  -printf "%P\n"| sort > $(TEItextTT).fl
	cat $(TEItextTT).fl | sed 's@/.*@@'|sort|uniq | xargs -I {} mkdir -p $(TEItextTT)/{}
	cat $(TEItextTT).fl | xargs -I {} cp $(TEItext)/{} $(TEItextTT)/{}
##$ANNOT_JOBS## number of files annotated in parallel by teiText2tt / TT2teiANA (default 1)
#### flexipipe uses the UDPipe and NameTag REST services (LINDAT): keep it moderate (e.g. 4-8)
ANNOT_JOBS ?= 1
##teiText2tt## annotate TEItext with flexipipe TEItextTT
teiText2tt: $(TEItextTT).fl
	cat $(TEItextTT).fl | xargs -P $(ANNOT_JOBS) -I {} \
	  make -e teiText2tt-single FILE=$(TEItextTT)/{}

teiText2tt-single: $(FILE)
	grep -q '</tok>' $(FILE) \
	&& echo "INFO: skipping $(FILE) because it is already annotated with TEItextTT" \
	||  $(FLEXIPIPE) \
	    process $(FILE) \
		  --tokenize \
			--backend udpipe --model czech-pdtc-ud-2.17-251125 \
			--ner-backend nametag --nametag-model nametag3-multilingual-conll-250203 \
			--language cs \
		  --tasks segment,tokenize,lemmatize,tag,ner \
			--writeback --writeback-engine xmltokenizer \
	    -O punctuation-split:hard


$(TEItextANA).fl: $(TEItextANA)
	find $(TEItextTT) -type f -name "*.xml"  -printf "%P\n"| sort > $(TEItextANA).fl
	cat $(TEItextANA).fl | sed 's@/.*@@'|sort|uniq | xargs -I {} mkdir -p $(TEItextANA)/{}
##TT2teiANA## convert TEItextTT to TEItextANA
TT2teiANA: $(TEItextANA).fl
	cat $(TEItextANA).fl | xargs -P $(ANNOT_JOBS) -I {} \
	  make -e TT2teiANA-single FILE=$(TEItextTT)/{} OUTPUT=$(TEItextANA)/{}


slurm-TT2teiANA:
	@mkdir -p logs/slurm
	@# Count total lines in the file
	@TOTAL_TASKS=$$(wc -l < $(TEItextANA).fl | tr -d ' '); \
	$(SLURM_ARRAY_N_SH); \
	LAST_TASK=$$(python3 -c "print(min($$TOTAL_TASKS, $(SLURM_ARRAY_START) + $$N - 1) - $(SLURM_ARRAY_START) + 1)"); \
	echo "INFO: submitting task lines $(SLURM_ARRAY_START)..$$(( $(SLURM_ARRAY_START) + LAST_TASK - 1 )) of $$TOTAL_TASKS (next: SLURM_ARRAY_START=$$(( $(SLURM_ARRAY_START) + LAST_TASK )))"; \
	sbatch $(SBATCH_EXCLUDE) --array=1-$$LAST_TASK%$(SLURM_MAX_CONCURRENT) \
	       --export=TASKS_FILE=$(TEItextANA).fl,SLURM_START=$(SLURM_ARRAY_START),VAR_NAME=RELPATH,MAKEFILE_TARGET=TT2teiANA-single-task \
				 --partition=cpu-troja,cpu-ms \
				 --gres=none \
				 --cpus-per-task=2 \
				 --mem=8G \
	       Scripts/slurm_submit_process.sh

TT2teiANA-single-task: $(TEItextTT)/$(RELPATH)
	@echo "INFO: processing TEItextTT to TEItextANA for $(TEItextTT)/$(RELPATH) to $(TEItextANA)/$(RELPATH)"
	make -e TT2teiANA-single FILE=$(TEItextTT)/$(RELPATH) OUTPUT=$(TEItextANA)/$(RELPATH)

TT2teiANA-single: $(FILE)
	@# conversion failure must not be reported as "not annotated"
	if grep -q '</tok>' $(FILE); then \
	  python Scripts/teitok2tei.py \
			--input $(FILE) \
			--output $(OUTPUT); \
	else \
	  echo "WARN: skipping $(FILE) because it is not annotated with TEItextTT or has no content"; \
	fi

###### Build TEI documents and corpus

process-build: corpus-template dist-tei-ana dist-tei

##$SLURM_BUILD_JOBS## chunks processed in parallel by slurm-process-build (BUILD_JOBS)
SLURM_BUILD_JOBS ?= 12
##$SLURM_BUILD_HEAP_GB## java heap (GB) of one java process (one chunk) of slurm-process-build
SLURM_BUILD_HEAP_GB ?= 12
##$SLURM_BUILD_HEAP_PCT## java heap in % of the memory reserved per java process, the rest is for JVM overhead (GC, metaspace, threads)
SLURM_BUILD_HEAP_PCT ?= 75
##$SLURM_BUILD_PARTITION## partition(s) of the slurm-process-build job
SLURM_BUILD_PARTITION ?= cpu-troja,cpu-ms
# computed by the recipe shell (no $(shell): make >= 4.4 exports variables to it)
SLURM_BUILD_MEM_GB = $$(( $(SLURM_BUILD_JOBS) * $(SLURM_BUILD_HEAP_GB) * 100 / $(SLURM_BUILD_HEAP_PCT) ))
##slurm-process-build## submit process-build (corpus-template, dist-tei-ana, dist-tei) as ONE slurm job on a cpu node:
#### chunks of $(BUILD_CHUNK) components, $(SLURM_BUILD_JOBS) java processes in parallel with -Xmx$(SLURM_BUILD_HEAP_GB)g each,
#### job memory = SLURM_BUILD_JOBS * SLURM_BUILD_HEAP_GB / SLURM_BUILD_HEAP_PCT %
#### the memory of one java process grows with the number of processed components: if a chunk fails with
#### java.lang.OutOfMemoryError, use smaller BUILD_CHUNK (and rerun: finished chunks are skipped)
#### logs: logs/slurm/build_<jobid>.out/.err, start/end in logs/PressMint-CZ.slurm.log
#### make slurm-process-build SLURM_BUILD_JOBS=8 BUILD_CHUNK=500
slurm-process-build:
	@mkdir -p logs/slurm
	@echo "INFO: $(SLURM_BUILD_JOBS) x -Xmx$(SLURM_BUILD_HEAP_GB)g, chunks of $(BUILD_CHUNK) components, job memory $(SLURM_BUILD_MEM_GB)G"
	sbatch $(SBATCH_EXCLUDE) --job-name=PressMint-build \
	       --partition=$(SLURM_BUILD_PARTITION) \
	       --gres=none \
	       --cpus-per-task=$$(( $(SLURM_BUILD_JOBS) + 1 )) \
	       --mem=$(SLURM_BUILD_MEM_GB)G \
	       --output=logs/slurm/build_%j.out \
	       --error=logs/slurm/build_%j.err \
	       --wrap='echo "$$(date +%Y-%m-%dT%T) START build $$SLURM_JOB_ID $$(hostname)" >> logs/PressMint-CZ.slurm.log; \
	               /usr/bin/time -v make process-build SAMPLE=$(SAMPLE) DATA=$(DATA) JAVA-MEMORY=$(SLURM_BUILD_HEAP_GB) BUILD_JOBS=$(SLURM_BUILD_JOBS) BUILD_CHUNK=$(BUILD_CHUNK); RC=$$?; \
	               echo "$$(date +%Y-%m-%dT%T) DONE build $$SLURM_JOB_ID $$(hostname) exit=$$RC" >> logs/PressMint-CZ.slurm.log; \
	               exit $$RC'

##corpus-template## create TEI corpus template with xi:include for all TEI.ana components, this is used as input for distribution XSLT stylesheet to create final TEI documents with included headers and text
#### include only TEI.ana components, because they are the most complete and contain all the information from TEI.text and TEI.facs
#### the file is rewritten only when the list of components changed (so that an interrupted chunked build can be resumed)
#### only components with the issue year (from the file name PressMint-CZ_YYYY-MM-DD-*, or the YYYY directory)
#### in CORPUS_YEAR_FROM..CORPUS_YEAR_TO are included, the others are reported as WARN and left out
CORPUS_YEAR_FROM ?= 1848
CORPUS_YEAR_TO ?= 1915
corpus-template:
	@{ echo '<?xml version="1.0" encoding="UTF-8"?>'; \
	  echo '<teiCorpus xmlns="http://www.tei-c.org/ns/1.0"'; \
	  echo '     xml:id="PressMint-CZ"'; \
	  echo '     xml:lang="cs">'; \
	  find $(TEItextANA) -type f -name "*.xml" -printf "%P\n" | LC_ALL=C sort \
	    | awk -v from=$(CORPUS_YEAR_FROM) -v to=$(CORPUS_YEAR_TO) -v stats=$(CORPUS_TEMPLATE).stats ' \
	        { y = ""; \
	          if (match($$0, /_[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) y = substr($$0, RSTART+1, 4); \
	          else if (match($$0, /^[0-9][0-9][0-9][0-9]\//)) y = substr($$0, 1, 4); \
	          if (y != "" && y+0 >= from && y+0 <= to) { inc++; printf "  <xi:include xmlns:xi=\"http://www.w3.org/2001/XInclude\" href=\"%s\"/>\n", $$0 } \
	          else { exc++; print "WARN: corpus-template: excluded " $$0 " (year " (y == "" ? "unknown" : y) " out of " from "-" to ")" > "/dev/stderr" } } \
	        END { print inc+0, exc+0 > stats }'; \
	  echo '</teiCorpus>'; } > $(CORPUS_TEMPLATE).tmp
	@if cmp -s $(CORPUS_TEMPLATE).tmp $(CORPUS_TEMPLATE); then \
	  rm -f $(CORPUS_TEMPLATE).tmp; echo "INFO: $(CORPUS_TEMPLATE) unchanged"; \
	else \
	  mv $(CORPUS_TEMPLATE).tmp $(CORPUS_TEMPLATE); echo "INFO: $(CORPUS_TEMPLATE) written"; \
	fi
	@read INC EXC < $(CORPUS_TEMPLATE).stats; rm -f $(CORPUS_TEMPLATE).stats; \
	  echo "INFO: corpus-template: $$INC components included, $$EXC excluded (years $(CORPUS_YEAR_FROM)-$(CORPUS_YEAR_TO))"

###### chunked build: the memory of one java process grows on the whole corpus (OOM even with 24 GB heap),
###### so the components are processed in chunks, each by a separate java process, the root file is written
###### at the end from the stats (word count, tag usages, newspapers, processed components) of all chunks
##$BUILD_DIR## working directory of the chunked build (chunk corpus templates and their stats)
BUILD_DIR := $(WORK)/build
##$BUILD_CHUNK## number of components in one chunk (one java process) of dist-tei / dist-tei-ana
BUILD_CHUNK ?= 500
##$BUILD_JOBS## number of chunks processed in parallel (each java process gets -Xmx$(JAVA-MEMORY)g)
BUILD_JOBS ?= 1
BUILD_CHUNKS_DIR = $(BUILD_DIR)/chunks
DISTRO_ARGS_ana = outDir=$(TEIANA) inComponentDir=$(TEItextANA) inFacsDir=$(TEIfacs) inHeaderDir=$(TEIheader) \
	inTaxonomiesDir=$(TAXONOMIES) type=TEI.ana projectConfig=$(CONFIG)
DISTRO_ARGS_tei = outDir=$(TEI) inComponentDir=$(TEItext) inFacsDir=$(TEIfacs) inHeaderDir=$(TEIheader) anaDir=$(TEIANA) \
	inTaxonomiesDir=$(TAXONOMIES) type=TEI projectConfig=$(CONFIG)

##build-chunks## split $(CORPUS_TEMPLATE) into corpus templates of $(BUILD_CHUNK) components ($(BUILD_CHUNKS_DIR)/chunkNNNNN.xml), only when the template is newer
build-chunks:
	@test -f $(CORPUS_TEMPLATE) || { echo "ERROR: missing $(CORPUS_TEMPLATE), run make corpus-template" >&2; exit 1; }
	@if [ $(BUILD_CHUNKS_DIR)/.done -nt $(CORPUS_TEMPLATE) ] && [ "$$(cat $(BUILD_CHUNKS_DIR)/.done)" = "$(BUILD_CHUNK)" ]; then \
	  echo "INFO: chunks in $(BUILD_CHUNKS_DIR) are up to date"; \
	else \
	  mkdir -p $(BUILD_CHUNKS_DIR) && find $(BUILD_CHUNKS_DIR) -maxdepth 1 -name 'chunk*' -type f -delete && \
	  grep '<xi:include' $(CORPUS_TEMPLATE) | split -l $(BUILD_CHUNK) -d -a 5 - $(BUILD_CHUNKS_DIR)/chunk && \
	  for l in $(BUILD_CHUNKS_DIR)/chunk?????; do \
	    { sed '/<xi:include/,$$d' $(CORPUS_TEMPLATE); cat $$l; echo '</teiCorpus>'; } > $$l.xml && rm -f $$l; \
	  done && echo $(BUILD_CHUNK) > $(BUILD_CHUNKS_DIR)/.done && \
	  echo "INFO: $$(ls $(BUILD_CHUNKS_DIR)/chunk*.xml | wc -l) chunks of $(BUILD_CHUNK) components in $(BUILD_CHUNKS_DIR)"; \
	fi

# one chunk (CHUNK=file, DIST_TYPE=ana|tei): skipped when its stats are newer than the chunk
dist-chunk:
	@STATS=$(abspath $(BUILD_DIR))/stats-$(DIST_TYPE)/$(notdir $(CHUNK)); \
	if [ "$$STATS" -nt "$(CHUNK)" ]; then echo "INFO: skipping $(DIST_TYPE) $(notdir $(CHUNK)), already done"; exit 0; fi; \
	echo "INFO: $(DIST_TYPE) $(notdir $(CHUNK)) started"; \
	$(SAXON) -xsl:Scripts/distro.xsl $(DISTRO_ARGS_$(DIST_TYPE)) statsOut=$$STATS.tmp $(abspath $(CHUNK)) \
	  && mv $$STATS.tmp $$STATS && echo "INFO: $(DIST_TYPE) $(notdir $(CHUNK)) done"

# all chunks of DIST_TYPE ($(BUILD_JOBS) in parallel), then the root file from their stats
dist-chunked: build-chunks
	@mkdir -p $(BUILD_DIR)/stats-$(DIST_TYPE)
	@ls $(BUILD_CHUNKS_DIR)/chunk*.xml | xargs -P $(BUILD_JOBS) -I {} \
	  $(MAKE) --no-print-directory dist-chunk CHUNK={} DIST_TYPE=$(DIST_TYPE) \
	  || { echo "ERROR: some $(DIST_TYPE) chunks failed (see above), rerun to process only the failed ones" >&2; exit 1; }
	@for c in $(BUILD_CHUNKS_DIR)/chunk*.xml; do \
	  test -f $(BUILD_DIR)/stats-$(DIST_TYPE)/$$(basename $$c) || { echo "ERROR: missing stats of $$c" >&2; exit 1; }; \
	done
	@# stats of chunks that no longer exist (BUILD_CHUNK changed) must not be counted
	@for s in $(BUILD_DIR)/stats-$(DIST_TYPE)/chunk*.xml; do \
	  test -f $(BUILD_CHUNKS_DIR)/$$(basename $$s) || rm -f $$s; \
	done
	$(SAXON) -xsl:Scripts/distro.xsl $(DISTRO_ARGS_$(DIST_TYPE)) statsDir=$(abspath $(BUILD_DIR))/stats-$(DIST_TYPE) $(CORPUS_TEMPLATE)

##dist-tei## create final TEI documents with included headers and text (chunked, see BUILD_CHUNK, BUILD_JOBS; needs dist-tei-ana)
dist-tei: $(TEI)
	$(MAKE) --no-print-directory dist-chunked DIST_TYPE=tei

##dist-tei-ana## create final TEI documents with included headers and text (chunked, see BUILD_CHUNK, BUILD_JOBS)
#### an interrupted build is resumed: chunks with stats newer than the chunk are skipped
dist-tei-ana: $(TEIANA)
	$(MAKE) --no-print-directory dist-chunked DIST_TYPE=ana


######setup and resources
####
prereq: parczech

##$PREREQ_CMDS## commands checked by check-prereq
PREREQ_CMDS = make jq python python3 perl java curl sed awk find xargs /usr/bin/time
##$PREREQ_FILES## files checked by check-prereq
PREREQ_FILES = Models/$(PERO_OCR_MODEL_NAME)/config.ini $(YOLO_MODEL) Scripts/bin/saxon.jar $(firstword $(FLEXIPIPE))
##$PREREQ_PYMODULES## python modules checked by check-prereq
PREREQ_PYMODULES = pero_ocr ultralytics numpy scipy shapely lxml cv2 reportlab
##$PREREQ_PERLMODULES## perl modules checked by check-prereq, only when perlbrew is initialized (perlbrew use, as in Scripts/slurm_submit_process.sh)
PREREQ_PERLMODULES = JSON XML::LibXML XML::LibXML::PrettyPrint PressMintCZ

##check-prereq## check that all commands, files and modules of the pipeline are available (incl. flexipipe with xmltokenizer)
#### all slurm-* jobs run it on the compute node before processing
check-prereq:
	@MISSING=0; \
	for c in $(PREREQ_CMDS); do \
	  command -v $$c >/dev/null 2>&1 || { echo "ERROR: missing command: $$c" >&2; MISSING=1; }; \
	done; \
	for f in $(PREREQ_FILES); do \
	  test -e $$f || { echo "ERROR: missing file: $$f" >&2; MISSING=1; }; \
	done; \
	for m in $(PREREQ_PYMODULES); do \
	  python -c "import $$m" >/dev/null 2>&1 || { echo "ERROR: missing python module: $$m ($$(command -v python))" >&2; MISSING=1; }; \
	done; \
	if [ -n "$$PERLBREW_PERL" ]; then \
	  echo "INFO: checking perl modules with perlbrew $$PERLBREW_PERL$${PERLBREW_LIB:+@$$PERLBREW_LIB} ($$(command -v perl))"; \
	  for m in $(PREREQ_PERLMODULES); do \
	    perl -I Scripts/lib -M$$m -e1 >/dev/null 2>&1 || { echo "ERROR: missing perl module: $$m" >&2; MISSING=1; }; \
	  done; \
	else \
	  echo "WARN: perlbrew is not initialized, skipping perl modules check"; \
	fi; \
	$(firstword $(FLEXIPIPE)) -c "import flexipipe, xmltokenizer" >/dev/null 2>&1 || { echo "ERROR: flexipipe or xmltokenizer is not available ($(FLEXIPIPE))" >&2; MISSING=1; }; \
	if [ $$MISSING -ne 0 ]; then echo "ERROR: prerequisites are missing" >&2; exit 1; fi; \
	echo "INFO: all prerequisites found"

parczech: Scripts/resources
	git clone https://github.com/ufal/ParCzech.git --no-checkout $</ParCzech --depth 10 -b master ;\
	cd $</ParCzech ;\
	git sparse-checkout init --cone  ;\
	git sparse-checkout set src/udpipe2 src/nametag2 src/lib || echo "directory exists"
	ln -s ParCzech/src/lib $</lib || : 
	ln -s ParCzech/src/udpipe2 $</udpipe2 || :
	ln -s ParCzech/src/nametag2 $</nametag2 || :
	### 
	cd $</ParCzech ;\
  git checkout ;\
  git pull

Scripts/resources:
	mkdir $@

setup-python: $(VENV_DIR)
	$(VENV_DIR)/bin/python -m pip install -r Scripts/requirements.txt

$(VENV_DIR):
	python3 -m venv $(VENV_DIR)
	. $(VENV_DIR)/bin/activate

setup-pero-ocr: setup-python $(PERO_OCR_STAMP)

$(PERO_OCR_STAMP):
	$(VENV_DIR)/bin/python -m pip install git+https://github.com/DCGM/pero-ocr.git@$(PERO_OCR_COMMIT)
	touch $@


$(PERO_OCR_MODEL_CONFIG):
	mkdir -p Models;\
	cd Models;\
	wget $(PERO_OCR_MODEL_URL) -O $(PERO_OCR_MODEL_NAME).$(PERO_OCR_MODEL_ARCHEXT);\
	unzip $(PERO_OCR_MODEL_NAME).$(PERO_OCR_MODEL_ARCHEXT)

$(YOLO_MODEL):
	mkdir -p Models/textbite;\
	wget $(YOLO_MODEL_URL) -O $@


###### Patches

patch-ids-filenames: $(PATCHDIR) 
	make patch-ids-names PATCHDIR=$(PATCHDIR) PATCHFILETYPE=f 

patch-ids-dirnames: $(PATCHDIR) 
	make patch-ids-names PATCHDIR=$(PATCHDIR) PATCHFILETYPE=d 

patch-ids-names: $(PATCHDIR)
	find $(PATCHDIR) -type $(PATCHFILETYPE) -name "PressMint-CZ_*" | \
	while read -r path; do \
	  newpath=$$(echo "$$path" | sed -E 's/^(.*PressMint-CZ_[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9a-f]+)[^\.]*/\1/') ;\
	  if [ "$$path" != "$$newpath" ]; then \
	      mv -- "$$path" "$$newpath" ; \
	  fi ; \
	done

patch-ids-content: $(PATCHDIR)
	find $(PATCHDIR) -type f -name "PressMint-CZ_*" | \
	while read -r path; do \
	  sed -Ei 's/(PressMint-CZ_[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9a-f]+)[^\." ]*/\1/g' "$$path" ; \
	done

###### Analyze failures


cnt-issues--issue-per-file = $(addprefix cnt-issues-, $(JSONissues) $(idMapping) $(TEIheader) $(imageRegions) $(TEItext) $(TEIfacs) $(TEItextTT) $(TEItextANA))
cnt-issues--issue-per-folder = $(addprefix cnt-issues-, $(xmlOCR) $(altoOCR))
cnt-issues: $(cnt-issues--issue-per-file) $(cnt-issues--issue-per-folder)

$(cnt-issues--issue-per-file): cnt-issues-%:
	@basename $* | tr '\n' '\t'
	@find $*/ -type f -not -empty|wc -l

$(cnt-issues--issue-per-folder): cnt-issues-%:
	@basename $* | tr '\n' '\t'
	@find $*/ -mindepth 2 -type d -not -empty|wc -l

cnt-year-issues--issue-per-file = $(addprefix cnt-year-issues-, $(idMapping) $(TEIheader) $(imageRegions) $(TEItext) $(TEIfacs) $(TEItextTT) $(TEItextANA))
cnt-year-issues--issue-per-folder = $(addprefix cnt-year-issues-, $(xmlOCR) $(altoOCR))
cnt-year-issues: 
	@FILE=cnt-year-issues.$(shell date +%Y-%m-%d).stat; \
	test -f $$FILE && mv $$FILE $$FILE.$(shell date +%s); \
	make -e $(cnt-year-issues--issue-per-file) $(cnt-year-issues--issue-per-folder) FILE=$$FILE | $(PIVOT)

$(cnt-year-issues--issue-per-file): cnt-year-issues-%:
	@for YEAR in `ls $*`; do \
	  basename $* | tr '\n' '\t' | tee -a $(FILE); \
	  echo $$YEAR | tr '\n' '\t' | tee -a $(FILE); \
	  find $*/$$YEAR -type f -not -empty|wc -l | tee -a $(FILE); \
	done

$(cnt-year-issues--issue-per-folder): cnt-year-issues-%:
	@for YEAR in `ls $*`; do \
	  basename $* | tr '\n' '\t' | tee -a $(FILE); \
	  echo $$YEAR | tr '\n' '\t' | tee -a $(FILE); \
	  find $*/$$YEAR -mindepth 1 -type d -not -empty|wc -l | tee -a $(FILE); \
	done




###### Help

help-intro:
	@echo "Pipeline of PressMint-CZ data processing:\n\t \n "
	@echo "Process data directories:\n\t./Sample when SAMPLE=1 variable is set\n\t./Data (default)\n\t$(DATA) (currently set)"
	@echo "Directories structure:\n\t$(IN)\n\t$(WORK)\n\t$(VIZ)\n\t$(DIST)"

help-variables:
	@echo "\033[1m\033[32mVARIABLES:\033[0m"
	@echo "Variable VAR with value 'value' can be set when calling target TARGET in $(MAKEFILE_LIST): make VAR=value TARGET\n"
	@awk '/^##\$$[a-zA-Z0-9_-]+/ { \
		comment = $$0; \
		getline; \
		split(comment, comment_parts, "##\\$$|##"); \
		var_name = comment_parts[2]; \
		desc = comment_parts[3]; \
		print var_name " " desc; \
	}' $(MAKEFILE_LIST) | while read -r var_name desc; do \
		eval current_val="\"\$$$${var_name}\""; \
		printf "\033[36m%-20s\033[0m %s \n\t=\033[1;33m%s \033[0m(current)\n" "$$var_name" "$$desc" "$$current_val"; \
	done


help-targets:
	@echo "\033[1m\033[32mTARGETS:\033[0m"
	@grep -E '^## *[a-zA-Z_-]+.*?##.*$$|^####' $(MAKEFILE_LIST) | awk 'BEGIN {FS = " *## *"}; {printf "\033[1m%s\033[0m\033[36m%-25s\033[0m %s\n", $$4, $$2, $$3}'



.PHONY: help test-level-% FORCE

# always out of date (prerequisite of rules that decide themselves whether to run)
FORCE:
## help ## print this help
help: help-intro help-variables help-targets

_test-level-%:
	@X=$$(echo "$*" | cut -d'-' -f1); \
	Y=$$(echo "$*" | cut -d'-' -f2); \
	if [ "$$X" = "$$Y" ]; then \
		echo "INFO: running on level $$X"; \
	else \
		echo "FATAL ERROR: expected level $$X but got $$Y ($(UUID_PATH))"; \
		exit 1; \
	fi


PIVOT = awk -F'\t' 'BEGIN { OFS=FS } \
	{ a[$$2,$$1]=$$3; years[$$2]=1; labels[$$1]=1 } \
	END { \
		nl=asorti(labels,l); \
		ny=asorti(years,y,"@ind_num_asc"); \
		printf "year"; \
		for(i=1;i<=nl;i++) printf "%s%s",FS,l[i]; \
		print ""; \
		for(j=1;j<=ny;j++) { \
			printf "%s",y[j]; \
			for(i=1;i<=nl;i++) printf "%s%s",FS,((y[j],l[i]) in a ? a[y[j],l[i]] : "-"); \
			print "" \
		} \
	}'