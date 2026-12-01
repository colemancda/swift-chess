/*
 * Entry point for the sjeng helper bundled in the app at Contents/Helpers/sjeng.
 *
 * The engine sources come from the External/sjeng submodule and are licensed
 * under the GNU General Public License, version 2; this helper is distributed
 * under the same license. The app runs it as a separate process and speaks the
 * xboard protocol over its standard input and output.
 */

#include "sjeng.h"

int main(int argc, char *argv[]) {
    return sjeng_main(argc, argv);
}
