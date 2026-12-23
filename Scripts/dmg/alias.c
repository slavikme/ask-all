// Prints a classic alias record for a file, which is how Finder stores a window's background picture.
// Run: alias <file>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#include <CoreServices/CoreServices.h>
#include <stdio.h>

int main(int argc, char **argv) {
    FSRef file;
    AliasHandle alias = NULL;
    if (argc != 2 || FSPathMakeRef((const UInt8 *)argv[1], &file, NULL) != noErr) return 1;
    if (FSNewAlias(NULL, &file, &alias) != noErr || !alias) return 1;
    fwrite(*alias, 1, GetAliasSize(alias), stdout);
    return 0;
}
