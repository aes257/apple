#!/bin/bash

git=$(sh /etc/profile; which git)
number_of_commits=$("$git" rev-list HEAD --count)
project_file_path="EduVPN/EduVPN.xcodeproj/project.pbxproj"

if [ -f "$project_file_path" ]; then
    sed -i tmp -E -e "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = ${number_of_commits};/g" $project_file_path
else
    echo "Error: Project file $project_file_path not found. Please make sure you're running this script from the root of the repo."
fi
