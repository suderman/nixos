{
  uid = 1000;
  description = "Jon Suderman";
  openssh.authorizedUsers = ["jon"];
  extraGroups = ["wheel"]; # sudo
}
