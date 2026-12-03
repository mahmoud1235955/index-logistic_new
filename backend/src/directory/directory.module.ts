import { Module } from '@nestjs/common';
import { DatabaseModule } from '../database';
import { IdentityModule } from '../identity/identity.module';
import { SearchModule } from '../search/search.module';
import { DirectoryAccess, DirectoryReviewController, ManageDirectoryController } from './manage-directory.controller';
import { PublicDirectoryController } from './public-directory.controller';
import { ReferenceController } from './reference.controller';
import { ReferenceImportController, ReferenceImportGuard } from './reference-import.controller';

@Module({
  imports: [DatabaseModule, IdentityModule, SearchModule],
  controllers: [PublicDirectoryController, ManageDirectoryController, DirectoryReviewController, ReferenceController, ReferenceImportController],
  providers: [DirectoryAccess, ReferenceImportGuard],
  exports: [DirectoryAccess],
})
export class DirectoryModule {}
