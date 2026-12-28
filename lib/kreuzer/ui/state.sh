# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/state.sh - mutable application state shared by screens, forms and drawing
#
# Depends on : nothing
# Globals    : declared and documented below
#
# Declared in one place so there is a single list of what can change at runtime.
# Terminal geometry lives in ui/term.sh, chart caches in viz/*.

# ------------------------------------------------------------------ screens
# In sidebar order. A screen NAME needs screen_NAME_load, _row, _title and _viz
# functions (see screens/).
SCREENS=(dashboard transactions daily categories wallets budget search trash scheduled)
SCR_LABEL=(Dashboard Transactions Daily Categories Wallets Budget Search Trash Scheduled)

# ------------------------------------------------------------------ navigation
SCREEN=dashboard               # current screen
MODE=list                      # list or form
SEL=0                          # selected index in ROWS_DATA
TOPROW=0                       # first visible row
printf -v MONTH '%(%Y-%m)T' -1 # month being viewed, YYYY-MM
printf -v DAY '%(%F)T' -1      # day on the Daily screen, YYYY-MM-DD

# ------------------------------------------------------------------ runtime
QUIT=0
TUI=0     # 1 while the alternate screen is active
RESIZED=0 # set by the WINCH trap, handled in draw
BUF=""    # frame buffer, flushed once per draw
MSG=""    # one-line message above the footer
SHOWVIZ=0 # chart toggle; meaning depends on terminal width

# ------------------------------------------------------------------ sorting and search
TXSORT="date"
TXREV=1 # 1 = descending
CATSORT=manual
CATREV=0
WALSORT=manual
WALREV=0
QUERY="" # last search query

# ------------------------------------------------------------------ cached data
ROWS_DATA=() # raw rows of the current list screen
TX=()        # transactions behind the current charts
WB=()        # wallets: id name balance lower upper
CS=()        # categories: id kind name spent quota
NW_TXT=""    # formatted net worth for the header
WMAX=1       # largest wallet balance, scale for wallet bars
SELECTABLE=1

# ------------------------------------------------------------------ forms and popups
FL=()     # field labels
FV=()     # field values
FA=()     # field types
FCUR=-1   # current field
FPREVFN="" # preview function
FVALID=""  # form validator
PVL=()    # preview lines
ALERTS=() # pending messages, "W:" warning or "G:" good news
PICK=()   # picker items: "id<TAB>label"
